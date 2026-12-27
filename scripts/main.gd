extends Node3D
## M1 car + driver's-seat view; M2 map (scripts/course_map.gd) with collision,
## signals, signs, level crossing and slope physics. Scene built from code.
## World is 1:1 metres. Car origin = rear-axle centre at ground level.
## Car-local convention in data: x = right, forward = metres ahead of rear axle.
## Godot conversion: local Vector3(x, y, -forward).

const VehicleModelScript := preload("res://scripts/vehicle_model.gd")
const CourseMapScript := preload("res://scripts/course_map.gd")
const TrafficScript := preload("res://scripts/traffic.gd")
const LessonsScript := preload("res://scripts/lessons.gd")
# Start pose: school vertical arterial, left lane heading north, level
# crossing and signal 1 ahead. Rear-axle centre, heading 0 = north.
const START_POS := Vector3(-81.75, 0.0, 62.0)
const START_HEADING: float = 0.0

var course_map: Node3D
var traffic: Node3D
var traffic_density: int = 8  # M3: Y cycles 0/4/8/12/16; --traffic=N
var contact_count: int = 0
var contact_cooldown: float = 0.0
var contact_message: String = ""
var car_pitch: float = 0.0
var overhead_height: float = 48.0
var car_data: Dictionary
var display_cfg: Dictionary
var model: RefCounted

var car_node: Node3D
var driver_camera: Camera3D
var overhead_camera: Camera3D
var steering_wheel_node: Node3D
var front_wheel_pivots: Array[Node3D] = []
var wheel_spinners: Array[Node3D] = []
var indicator_lamps: Dictionary = {}
var brake_lamps: Array[MeshInstance3D] = []

var head_yaw: float = 0.0    # + = look left, human neck range
var head_pitch: float = deg_to_rad(-11.0)  # + = look up; -11 deg default: horizon upper-third, steering-wheel top (~21 deg below eye) just enters the calibrated frame bottom (-22 deg); dash rear edge (~40 deg below) physically cannot at 22 deg vFOV
var viewing_distance_m: float
var display_height_m: float

var indicator: int = 0  # -1 right, 0 off, +1 left
var hazard: bool = false
var blink_time: float = 0.0

var assist_corners: bool = false
var assist_path: bool = false
var assist_peripheral: bool = false  # F4: peripheral motion cue (training aid, off by default)
var peripheral_left: ColorRect
var peripheral_right: ColorRect
var abs_label: Label
var overhead_view: bool = false
var iso_view: bool = false  # QA: exterior iso camera (--iso)
var mirror_mode: int = 1  # M cycles: 0=physical mirrors only, 1=physical+HUD aid, 2=off
# Mirror angle adjustment (1/2/3 select left/interior/right, Shift+arrows
# adjust, 0 resets selected). Offsets in degrees, persisted. Index order
# everywhere below: 0=interior, 1=left door, 2=right door.
var mirror_selected: int = 0
var mirror_yaw_deg: Array[float] = [0.0, 0.0, 0.0]
var mirror_pitch_deg: Array[float] = [0.0, 0.0, 0.0]
const MIRROR_NAMES: Array[String] = ["ルームミラー", "左ドアミラー", "右ドアミラー"]
# HUD mirror size (B cycles): 0=実角 (angular size matched to the real
# mirror as seen from the eye), 1=標準補助 (default aid: interior ~real
# angular size, door mirrors enlarged), 2=大補助. Per-mirror factors
# relative to the base rect; math in docs/vision.md.
var mirror_hud_size_mode: int = 1
const MIRROR_HUD_SIZE_NAMES: Array[String] = ["実角", "標準補助", "大補助"]
const MIRROR_HUD_SIZE_FACTORS: Array = [[1.0, 0.45, 0.76], [1.0, 1.0, 1.0], [1.25, 1.35, 1.35]]
var mirrors_on: bool = true  # legacy QA flag (--no-mirrors sets mode 2)
var corner_markers: Array[MeshInstance3D] = []
var path_mesh_instance: MeshInstance3D

var hud_label: Label
var message_label: Label
var speed_label: Label
var gear_labels: Dictionary = {}
var help_label: Label
var calib_label: Label
var hud_panels: Array[PanelContainer] = []
var calib_panel: PanelContainer
var show_calib: bool = false
var show_help: bool = true
var mirror_rects: Array[TextureRect] = []
var mirror_borders: Array[ColorRect] = []
var mirror_cameras: Array[Camera3D] = []
var mirror_defs: Array[Dictionary] = []
var physical_mirrors: Array[MeshInstance3D] = []
var cluster_speed_needle: Node3D
var cluster_tach_needle: Node3D
var cluster_speed_label: Label3D
var surface_label: Label
var ground_material: StandardMaterial3D
var surfaces: Array = []
var surface_index := 0
var screenshot_path: String = ""
var fov_override_deg: float = 0.0  # QA only (--fov=45): FOV comparison shots; default stays calibrated
# Human-vision FOV modes (docs/vision.md). G cycles. Calibrated is the default
# and the only geometrically true one; the wider modes compress angles onto a
# small screen and are explicit training aids, like the overhead view.
const FOV_MODE_NAMES: Array[String] = ["標準", "校正", "広角"]
const FOV_MODE_HFOV: Array[float] = [65.0, 0.0, 75.0]  # horizontal target; 0 = calibrated 1:1
var fov_mode: int = 0  # default: 標準 h65 (core field); 校正 is true 1:1 but only ~30-38deg h on a laptop
var seat_fore_m: float = 0.0  # virtual seat fore/aft, +/-0.10 m (I/K)
var seat_height_m: float = 0.0  # virtual seat height, +/-0.06 m (U/J)
var quick_yaw: float = 0.0  # instant quick-look offset: tap [ ] = 45 deg, keep holding = 90 deg
var quick_held_s: float = 0.0
var mouse_idle_s: float = 0.0  # auto-return gaze after 3 s without mouse movement
var auto_return_on: bool = true  # L toggles
var quick_look_qa: int = 0
var vignette_on: bool = false  # N: peripheral dimming attention cue, off by default
var vignette_rect: ColorRect
var frame_count: int = 0
var hold_demo_steering: bool = false

# Scripted drive-through (--drive-test): feeds the same digital inputs a player
# gives (throttle/brake/steer keys + F/R shift requests) through _process.
var drive_test: bool = false
var drive_time: float = 0.0
var drive_phase: int = 0
var drive_phase_time: float = 0.0
var drive_shifts_done: int = 0
var drive_max_speed_kmh: float = 0.0
var drive_min_z: float = 0.0
var drive_stop_z: float = 0.0
var drive_reverse_start_z: float = 0.0
var drive_shots: Dictionary = {}
var drive_telemetry_acc: float = 0.0
var drive_waypoint: int = 0
var brake_start_z: float = 0.0
var dry_brake_dist: float = 0.0
var wet_brake_dist: float = 0.0
var brake_stage: int = 0

# M4: time of day / weather / lights / wipers (docs/M4.md).
# O cycles time, P cycles weather, ; cycles lights (right stalk in a real
# RHD car), ' cycles wipers (LEFT stalk, Japanese convention).
const TIME_NAMES: Array[String] = ["昼", "夕方", "夜"]
const WEATHER_NAMES: Array[String] = ["晴れ", "曇り", "雨"]
const LIGHT_NAMES: Array[String] = ["消灯", "スモール", "ヘッドライト"]
const WIPER_NAMES: Array[String] = ["停止", "間欠", "低速", "高速"]
var time_of_day: int = 0  # 0 day, 1 evening, 2 night
var weather: int = 0      # 0 clear, 1 cloudy, 2 rain
var light_mode: int = 0   # 0 off, 1 small/position, 2 headlights
var wiper_mode: int = 0   # 0 off, 1 intermittent, 2 low, 3 high
var wiper_phase: float = 0.0  # sweep position 0..1 (0 = parked)
var wiper_rest_s: float = 0.0 # intermittent pause timer
var env_ref: Environment
var sun_ref: DirectionalLight3D
var headlight_spots: Array[SpotLight3D] = []
var headlamp_meshes: Array[MeshInstance3D] = []
var wiper_pivots: Array[Node3D] = []
var rain_particles: CPUParticles3D
var rain_overlay: ColorRect
# M5 lessons/menu (docs/M5.md). Tab menu, 0 free, 1-8 lessons, Enter retry.
var lesson_engine: RefCounted = LessonsScript.new()
var menu_open: bool = true
var lesson_active: bool = false
var lesson_panel: PanelContainer
var lesson_label: Label
var lesson_flags: Dictionary = {}
var lesson_test: bool = false
var lesson_test_idx: int = 0
var lesson_test_time: float = 0.0
var lesson_test_results: Array = []
var lesson_test_stage: int = 0
var lesson_test_single: bool = false
var cabin_lights: Array[OmniLight3D] = []

func _has_traffic_arg() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--traffic="):
			return true
	return false

func load_json(path: String) -> Dictionary:
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	push_error("Failed to parse JSON: " + path)
	return {}

# T-000006: tracked display_calibration.json holds shared defaults only.
# Personal values live in display_calibration.local.json (gitignored),
# merged over the defaults at startup and the only file ever written.
const DISPLAY_CFG_DEFAULT := "res://data/display_calibration.json"
const DISPLAY_CFG_LOCAL := "res://data/display_calibration.local.json"

func load_display_cfg() -> Dictionary:
	var cfg: Dictionary = load_json(DISPLAY_CFG_DEFAULT)
	if FileAccess.file_exists(DISPLAY_CFG_LOCAL):
		var local: Dictionary = load_json(DISPLAY_CFG_LOCAL)
		for key in local.keys():
			cfg[key] = local[key]
	return cfg

func _ready() -> void:
	car_data = load_json("res://data/cars/sienta_class.json")
	display_cfg = load_display_cfg()
	display_height_m = float(display_cfg["display_height_m"])
	viewing_distance_m = float(display_cfg["viewing_distance_m"])
	fov_mode = clampi(int(display_cfg.get("fov_mode", 0)), 0, 2)
	seat_fore_m = clampf(float(display_cfg.get("seat_fore_m", 0.0)), -0.10, 0.10)
	seat_height_m = clampf(float(display_cfg.get("seat_height_m", 0.0)), -0.06, 0.06)
	var myaw: Array = display_cfg.get("mirror_yaw_deg", [0.0, 0.0, 0.0])
	var mpitch: Array = display_cfg.get("mirror_pitch_deg", [0.0, 0.0, 0.0])
	for i in range(3):
		if i < myaw.size():
			mirror_yaw_deg[i] = clampf(float(myaw[i]), -15.0, 15.0)
		if i < mpitch.size():
			mirror_pitch_deg[i] = clampf(float(mpitch[i]), -10.0, 10.0)
	mirror_hud_size_mode = clampi(int(display_cfg.get("mirror_hud_size_mode", 1)), 0, 2)
	model = VehicleModelScript.new(car_data)
	var dyn0: Dictionary = car_data["dynamics"]
	# Surface types (mu from shared JSON; ranges/sources in docs/physics.md).
	surfaces = [
		{"name": "アスファルト・乾", "mu": float(dyn0["mu_dry_asphalt"]), "color": Color(0.2, 0.22, 0.25)},
		{"name": "アスファルト・湿", "mu": float(dyn0["mu_wet_asphalt"]), "color": Color(0.11, 0.13, 0.17)},
		{"name": "コンクリート・乾", "mu": float(dyn0["mu_concrete_dry"]), "color": Color(0.42, 0.42, 0.4)},
		{"name": "コンクリート・湿", "mu": float(dyn0["mu_concrete_wet"]), "color": Color(0.28, 0.29, 0.28)},
		{"name": "土・乾", "mu": float(dyn0["mu_dirt_dry"]), "color": Color(0.36, 0.27, 0.17)},
		{"name": "土・湿", "mu": float(dyn0["mu_dirt_wet"]), "color": Color(0.22, 0.16, 0.1)},
		{"name": "砂利・乾", "mu": float(dyn0["mu_gravel_dry"]), "color": Color(0.34, 0.3, 0.25)},
		{"name": "砂利・湿", "mu": float(dyn0["mu_gravel_wet"]), "color": Color(0.27, 0.24, 0.2)},
	]

	_build_environment()
	course_map = CourseMapScript.new()
	add_child(course_map)
	course_map.build()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--traffic="):
			traffic_density = clampi(int(arg.trim_prefix("--traffic=")), 0, 24)
	if "--drive-test" in OS.get_cmdline_user_args() and not _has_traffic_arg():
		traffic_density = 0  # deterministic scripted route (T-000010 acceptance 5)
	traffic = TrafficScript.new()
	add_child(traffic)
	traffic.build(course_map, traffic_density)
	if "--drive-test" in OS.get_cmdline_user_args() and not _has_traffic_arg():
		traffic.enabled = false
		traffic.visible = false
	ground_material = course_map.road_material
	car_node = _build_car()
	add_child(car_node)
	_build_cameras()
	_build_assists()
	_build_hud()
	_build_mirrors()
	_apply_surface(0)
	_build_m4()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--time="):
			time_of_day = clampi(int(arg.trim_prefix("--time=")), 0, 2)
		if arg.begins_with("--weather="):
			weather = clampi(int(arg.trim_prefix("--weather=")), 0, 2)
		if arg.begins_with("--lights="):
			light_mode = clampi(int(arg.trim_prefix("--lights=")), 0, 2)
		if arg.begins_with("--wiper="):
			wiper_mode = clampi(int(arg.trim_prefix("--wiper=")), 0, 3)
	_apply_time_weather()
	_reset_to_start()
	model.last_shift_message = ""
	_build_lesson_ui()
	if "--free" in OS.get_cmdline_user_args() or "--drive-test" in OS.get_cmdline_user_args() or "--self-test" in OS.get_cmdline_user_args() or screenshot_path != "":
		menu_open = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lesson="):
			_start_lesson(clampi(int(arg.trim_prefix("--lesson=")), 1, 8))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--lesson-test="):
			lesson_test = true
			lesson_test_single = true
			menu_open = false
			traffic.enabled = false
			traffic.visible = false
			_start_lesson(clampi(int(arg.trim_prefix("--lesson-test=")), 1, 8))
	if "--lesson-test" in OS.get_cmdline_user_args():
		lesson_test = true
		menu_open = false
		traffic_density = 0
		traffic.set_density(0)
		traffic.enabled = false
		traffic.visible = false
		_start_lesson(1)
	_update_lesson_ui()
	_apply_fov()
	_update_car_transform()

	if "--self-test" in OS.get_cmdline_user_args():
		var ok: bool = _run_self_test()
		get_tree().quit(0 if ok else 1)
	# Dev/QA: --screenshot=/tmp/out.png [--overhead] [--assists]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			screenshot_path = arg.trim_prefix("--screenshot=")
	if "--overhead" in OS.get_cmdline_user_args() or "--iso" in OS.get_cmdline_user_args():
		overhead_view = true
		iso_view = "--iso" in OS.get_cmdline_user_args()
		overhead_camera.current = true
		driver_camera.current = false
	if "--assists" in OS.get_cmdline_user_args():
		assist_corners = true
		assist_path = true
	if "--peripheral-assist" in OS.get_cmdline_user_args():
		assist_peripheral = true
		hold_demo_steering = true
	if "--look-down" in OS.get_cmdline_user_args():
		head_pitch = deg_to_rad(-30.0)
	if "--look-left" in OS.get_cmdline_user_args():
		head_yaw = deg_to_rad(45.0)
	if "--look-left-down" in OS.get_cmdline_user_args():
		# Glance at the passenger seat: cushion centre is ~110 deg left / 38 deg
		# down from the eye, backrest spans ~119-138 deg left. Yaw 112 / pitch
		# -27 frames cushion + lower backrest diagonally (within neck range).
		head_yaw = deg_to_rad(108.0)
		head_pitch = deg_to_rad(-29.0)
	if "--look-right" in OS.get_cmdline_user_args():
		head_yaw = deg_to_rad(-40.0)
	if "--look-back" in OS.get_cmdline_user_args():
		head_yaw = deg_to_rad(-165.0)
		head_pitch = deg_to_rad(0.0)
	if "--look-back-left" in OS.get_cmdline_user_args():
		head_yaw = deg_to_rad(165.0)
		head_pitch = deg_to_rad(0.0)
	if "--no-help" in OS.get_cmdline_user_args():
		show_help = false
	if "--calib" in OS.get_cmdline_user_args():
		show_calib = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fov="):
			fov_override_deg = float(arg.trim_prefix("--fov="))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fov-mode="):  # QA only; does not persist
			fov_mode = clampi(int(arg.trim_prefix("--fov-mode=")), 0, 2)
			_apply_fov()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--surface="):  # QA only
			_apply_surface(int(arg.trim_prefix("--surface=")))
	if "--vignette" in OS.get_cmdline_user_args():  # QA only
		vignette_on = true
	if "--quick-look-left" in OS.get_cmdline_user_args():  # QA only: as if [ tapped
		quick_look_qa = 1
		quick_yaw = deg_to_rad(45.0)
	if "--quick-look-right" in OS.get_cmdline_user_args():
		quick_look_qa = -1
		quick_yaw = deg_to_rad(-45.0)
	if "--look-mirror" in OS.get_cmdline_user_args():  # glance up-right at physical mirrors
		head_yaw = deg_to_rad(20.0)
		head_pitch = deg_to_rad(13.0)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mirror-adjust="):  # QA: index,yaw_deg,pitch_deg (not persisted)
			var mp: PackedStringArray = arg.trim_prefix("--mirror-adjust=").split(",")
			if mp.size() == 3:
				var mi: int = clampi(int(mp[0]), 0, 2)
				mirror_selected = mi
				mirror_yaw_deg[mi] = clampf(float(mp[1]), -15.0, 15.0)
				mirror_pitch_deg[mi] = clampf(float(mp[2]), -10.0, 10.0)
		if arg.begins_with("--mirror-size="):  # QA only
			mirror_hud_size_mode = clampi(int(arg.trim_prefix("--mirror-size=")), 0, 2)
	if fov_override_deg > 0.0:
		driver_camera.fov = fov_override_deg
	if "--no-mirrors" in OS.get_cmdline_user_args():
		mirrors_on = false
		mirror_mode = 2
	if "--no-hud" in OS.get_cmdline_user_args():
		for panel in hud_panels:
			panel.visible = false
		message_label.visible = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pose="):  # QA: x,z,heading_deg
			var parts: PackedStringArray = arg.trim_prefix("--pose=").split(",")
			if parts.size() == 3:
				model.position = Vector3(float(parts[0]), 0.0, float(parts[1]))
				model.heading = deg_to_rad(float(parts[2]))
				model.gear_index = 3
		if arg.begins_with("--overhead-height="):
			overhead_height = float(arg.trim_prefix("--overhead-height="))
		if arg.begins_with("--signal-time="):
			course_map.map_time = float(arg.trim_prefix("--signal-time="))
			course_map.update_map(0.0)
	if screenshot_path != "" and not lesson_active and not "--menu" in OS.get_cmdline_user_args():
		menu_open = false
	if "--drive-test" in OS.get_cmdline_user_args():
		drive_test = true
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--drive-wp="):
				drive_wp_index = int(arg.trim_prefix("--drive-wp="))
				var wp0: Vector2 = drive_route[drive_wp_index]["p"]
				var prev0: Vector2 = drive_route[maxi(drive_wp_index - 1, 0)]["p"]
				model.position = Vector3(prev0.x, 0.0, prev0.y)
				model.heading = atan2(-(wp0.x - prev0.x), -(wp0.y - prev0.y))
				model.gear_index = 3
				drive_phase = 1
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path("res://screenshots/drive"))
		print("DRIVE-TEST start: route (signal/crank/town/narrow/parking), S-curve, slope, braking")
	_layout_hud()

# ---------------------------------------------------------------- materials / primitives

func mat(color: Color, roughness: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	if roughness > 0.8:
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m

func unshaded(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m

func box(parent: Node, pos: Vector3, size: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

# Panel spanning two (forward, height) points at lateral x. Rotation sign:
# Godot -Z is forward, so a nose lower than the cowl needs negative rotation.x.
func sloped_panel(parent: Node, x: float, width: float, thickness: float,
		fwd_a: float, y_a: float, fwd_b: float, y_b: float, material: Material) -> MeshInstance3D:
	var df: float = fwd_b - fwd_a
	var dy: float = y_b - y_a
	var len: float = sqrt(df * df + dy * dy)
	return box(parent, local_pos(x, (y_a + y_b) * 0.5, (fwd_a + fwd_b) * 0.5),
		Vector3(width, thickness, len), material, Vector3(atan2(dy, df), 0, 0))

func triangle_panel(parent: Node, x: float, pts: Array, material: Material) -> MeshInstance3D:
	# Flat triangle in the Y/forward plane at lateral x. pts = [[fwd,y],...] x3.
	var verts := PackedVector3Array()
	for pt in pts:
		verts.append(local_pos(x, float(pt[1]), float(pt[0])))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	parent.add_child(mi)
	return mi

func cylinder(parent: Node, pos: Vector3, radius: float, height: float, material: Material, rot: Vector3 = Vector3.ZERO, top_radius: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 20
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func eye_x_hint(data: Dictionary) -> float:
	return float(data["eye_point_m"]["eye_lateral_m"])

func eye_fwd_hint(data: Dictionary) -> float:
	return float(data["eye_point_m"]["eye_forward_from_rear_axle_m"])

func local_pos(x: float, y: float, forward: float) -> Vector3:
	return Vector3(x, y, -forward)

# ---------------------------------------------------------------- world

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.45, 0.62, 0.8)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.8, 0.85)
	e.ambient_light_energy = 0.72
	env.environment = e
	add_child(env)
	env_ref = e
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	sun_ref = sun

func _apply_surface(idx: int) -> void:
	surface_index = wrapi(idx, 0, surfaces.size())
	var surf: Dictionary = surfaces[surface_index]
	model.surface_mu = float(surf["mu"])
	model.surface_wet = surface_index % 2 == 1
	# M4 rain override (T-000014): rain wets any surface and raises the
	# water depth above the 0.5 mm reference, so braking lengthens via
	# the physics water-depth term. Dry weather restores the reference.
	if weather == 2:
		model.surface_wet = true
		if surface_index == 0:
			model.surface_mu = float(car_data["dynamics"]["mu_wet_asphalt"])
		model.water_depth_mm = 1.2
	else:
		model.water_depth_mm = float(car_data["dynamics"]["water_depth_reference_mm"])
	if ground_material:
		ground_material.albedo_color = surf["color"]
	# Panel already shows the surface; only warn prominently on low-mu surfaces.
	if model.surface_mu < 0.6:
		model.last_shift_message = "路面: %s（μ=%.2f）制動距離↑" % [surf["name"], model.surface_mu]
	else:
		model.last_shift_message = ""

# ---------------------------------------------------------------- M4 weather/time

func _build_m4() -> void:
	# Headlight beams: two SpotLights at the lamp positions, aimed forward
	# and slightly down (low beam). Energy set by light_mode.
	for side in [-1.0, 1.0]:
		var spot := SpotLight3D.new()
		spot.position = local_pos(side * 0.55, 0.72, 3.45)
		spot.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
		spot.light_color = Color(1.0, 0.96, 0.85)
		spot.light_energy = 0.0
		spot.spot_range = 55.0
		spot.spot_angle = 32.0
		spot.shadow_enabled = false
		car_node.add_child(spot)
		headlight_spots.append(spot)
	# Animated wipers on the windshield (parked boxes already exist at the
	# cowl; these pivots sweep the glass). Pivot at glass base, arm up the
	# raked glass; rotation.z sweeps across.
	var dark := mat(Color(0.1, 0.1, 0.11), 0.7)
	for side in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = local_pos(side * 0.34, 1.04, 2.40)
		pivot.rotation.x = deg_to_rad(35.0)
		car_node.add_child(pivot)
		box(pivot, Vector3(0, 0.24, -0.015), Vector3(0.01, 0.44, 0.008), dark)
		box(pivot, Vector3(0, 0.38, -0.02), Vector3(0.02, 0.44, 0.01), dark)
		wiper_pivots.append(pivot)
	# Rain streaks around the car (CPU particles: llvmpipe-safe).
	rain_particles = CPUParticles3D.new()
	rain_particles.amount = 1400
	rain_particles.lifetime = 0.9
	rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_particles.emission_box_extents = Vector3(22, 1, 22)
	rain_particles.direction = Vector3(0.12, -1, 0)
	rain_particles.spread = 2.0
	rain_particles.initial_velocity_min = 11.0
	rain_particles.initial_velocity_max = 14.0
	rain_particles.gravity = Vector3.ZERO
	rain_particles.scale_amount_min = 0.5
	rain_particles.scale_amount_max = 1.0
	var drop := BoxMesh.new()
	drop.size = Vector3(0.004, 0.28, 0.004)
	drop.material = unshaded(Color(0.75, 0.82, 0.9, 0.55))
	rain_particles.mesh = drop
	rain_particles.position = Vector3(0, 14, 0)
	rain_particles.emitting = false
	car_node.add_child(rain_particles)
	# Windshield droplets overlay: alpha builds in rain, wiper sweep clears.
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	rain_overlay = ColorRect.new()
	rain_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	rain_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item; uniform float strength : hint_range(0.0, 1.0) = 0.0; float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); } void fragment(){ vec2 g = UV * vec2(90.0, 55.0); vec2 cell = floor(g); float h = hash(cell); vec2 c = fract(g) - vec2(0.3 + 0.4 * hash(cell + 7.0), 0.3 + 0.4 * hash(cell + 13.0)); float d = length(c); float drop = smoothstep(0.16, 0.05, d) * step(0.55, h); COLOR = vec4(vec3(0.85, 0.9, 0.95), drop * strength * 0.5); }"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	rain_overlay.material = sm
	rain_overlay.visible = false
	layer.add_child(rain_overlay)

func _apply_time_weather() -> void:
	# Sky / sun / ambient per time x weather. Evening sun is low and warm
	# (west glare), night is dark blue with street lamps + headlights
	# carrying visibility; rain/cloud flatten and darken, fog shortens
	# sight distance (markings/signals must still read: acceptance 1).
	var sky: Array = [Color(0.45, 0.62, 0.8), Color(0.85, 0.55, 0.35), Color(0.03, 0.05, 0.1)]
	var amb: Array = [Color(0.75, 0.8, 0.85), Color(0.7, 0.55, 0.45), Color(0.25, 0.3, 0.42)]
	var amb_e: Array = [0.72, 0.5, 0.2]
	var sun_e: Array = [1.0, 0.75, 0.06]
	var sun_rot: Array = [Vector3(-50, -35, 0), Vector3(-12, -95, 0), Vector3(-40, 60, 0)]
	var sun_col: Array = [Color(1, 0.98, 0.92), Color(1, 0.62, 0.38), Color(0.6, 0.7, 0.9)]
	var c: Color = sky[time_of_day]
	var a: Color = amb[time_of_day]
	var se: float = sun_e[time_of_day]
	var ae: float = amb_e[time_of_day]
	if weather == 1:  # cloudy: grey, flat
		c = c.lerp(Color(0.55, 0.58, 0.62), 0.65)
		se *= 0.45
		ae *= 0.9
	elif weather == 2:  # rain: darker grey-blue
		c = c.lerp(Color(0.32, 0.38, 0.45), 0.7)
		se *= 0.3
		ae *= 0.8
	if time_of_day == 2:
		c = c.darkened(0.55)
	env_ref.background_color = c
	env_ref.ambient_light_color = a
	env_ref.ambient_light_energy = ae
	env_ref.fog_enabled = weather > 0 or time_of_day == 2
	env_ref.fog_light_color = c.darkened(0.45) if time_of_day == 2 else c
	env_ref.fog_density = [0.0, 0.0022, 0.0055][weather] + (0.0012 if time_of_day == 2 else 0.0)
	sun_ref.rotation_degrees = sun_rot[time_of_day]
	sun_ref.light_energy = se
	sun_ref.light_color = sun_col[time_of_day]
	sun_ref.shadow_enabled = time_of_day != 2 and weather == 0
	course_map.set_street_lamps([0.0, 0.7, 1.6][time_of_day])
	traffic.set_headlights(time_of_day > 0 or weather == 2)
	for cl in cabin_lights:
		cl.light_energy = [0.55, 0.35, 0.22][time_of_day]
	rain_particles.emitting = weather == 2
	rain_overlay.visible = weather == 2
	_apply_surface(surface_index)
	_apply_lights()

func _apply_lights() -> void:
	var beam: float = [0.0, 0.0, 5.0][light_mode]
	if time_of_day == 0 and weather == 0:
		beam *= 0.35  # daytime running: beam barely visible, as in reality
	for spot in headlight_spots:
		spot.light_energy = beam
	var lamp_c: Color = [Color(0.55, 0.57, 0.52), Color(0.95, 0.9, 0.7), Color(1.0, 0.97, 0.85)][light_mode]
	for lamp in headlamp_meshes:
		lamp.material_override = unshaded(lamp_c)

func _update_wipers(delta: float) -> void:
	# Sweep rates like a real wiper: intermittent one sweep per ~5 s,
	# low ~45 sweeps/min, high ~70/min. Phase 0..1 = out and back.
	if wiper_mode == 0:
		wiper_phase = move_toward(wiper_phase, 0.0, delta * 1.6)
	else:
		var rate: float = [0.0, 0.75, 0.75, 1.17][wiper_mode]  # sweeps per second
		if wiper_mode == 1 and wiper_phase == 0.0:
			wiper_rest_s += delta
			if wiper_rest_s < 4.0:
				rate = 0.0
			else:
				wiper_rest_s = 0.0
				wiper_phase = 0.001
		wiper_phase = fmod(wiper_phase + delta * rate, 1.0)
	var sweep: float = sin(wiper_phase * PI)  # 0 parked, 1 top of sweep
	for i in range(wiper_pivots.size()):
		var side: float = -1.0 if i == 0 else 1.0
		wiper_pivots[i].rotation.z = side * deg_to_rad(84.0) * (1.0 - sweep) - side * deg_to_rad(4.0)
	if rain_overlay and rain_overlay.visible:
		# Droplets: build up in rain, each sweep clears most of them.
		var cleared: float = 0.25 if wiper_mode > 0 else 1.0
		var strength: float = cleared + (1.0 - cleared) * (1.0 - sweep) * 0.6
		(rain_overlay.material as ShaderMaterial).set_shader_parameter("strength", strength)


func _reset_to_start() -> void:
	model.reset()
	model.position = START_POS
	model.heading = START_HEADING
	car_pitch = 0.0

# ---------------------------------------------------------------- car


# Front seat built from primitives but with a readable silhouette: cushion with
# front roll + side bolsters + warm centre insert + stitch lines, contoured
# backrest (insert, bolsters, shoulder taper, rear shell + map pocket),
# headrest on chrome posts. seat_x = cushion centre, eye_fwd = eye position.
func _build_front_seat(car: Node3D, seat_x: float, eye_fwd: float, m: Dictionary) -> void:
	var fabric: Material = m["fabric"]
	var insert: Material = m["insert"]
	var bolster: Material = m["bolster"]
	var accent: Material = m["accent"]
	var chrome: Material = m["chrome"]
	var dark: Material = m["dark"]
	var cushion_fwd: float = eye_fwd - 0.28
	# Slide rails + pedestal.
	for dx in [-0.18, 0.18]:
		box(car, local_pos(seat_x + dx, 0.47, cushion_fwd), Vector3(0.05, 0.04, 0.52), chrome)
	box(car, local_pos(seat_x, 0.53, cushion_fwd), Vector3(0.44, 0.1, 0.42), dark)
	# Cushion: skirt, main pad, front roll, bolsters, insert, stitching.
	box(car, local_pos(seat_x, 0.57, cushion_fwd), Vector3(0.56, 0.07, 0.56), bolster)
	box(car, local_pos(seat_x, 0.64, cushion_fwd), Vector3(0.54, 0.13, 0.54), fabric)
	cylinder(car, local_pos(seat_x, 0.66, cushion_fwd + 0.27), 0.075, 0.48, fabric,
		Vector3(0, 0, PI * 0.5))
	for side in [-1.0, 1.0]:
		box(car, local_pos(seat_x + side * 0.235, 0.7, cushion_fwd),
			Vector3(0.09, 0.11, 0.5), bolster, Vector3(0, 0, deg_to_rad(-side * 16.0)))
	box(car, local_pos(seat_x, 0.71, cushion_fwd - 0.02), Vector3(0.34, 0.025, 0.42), insert)
	for dz in [-0.16, 0.0, 0.16]:
		box(car, local_pos(seat_x, 0.725, cushion_fwd - 0.02 + dz),
			Vector3(0.34, 0.003, 0.004), accent)
	for dx in [-0.11, 0.11]:
		box(car, local_pos(seat_x + dx, 0.725, cushion_fwd - 0.02),
			Vector3(0.004, 0.003, 0.42), accent)
	# Backrest on a reclined pivot (top rearward), children in pivot space:
	# +y up the back, -z toward the front of the car.
	var pivot := Node3D.new()
	pivot.position = local_pos(seat_x, 0.7, eye_fwd - 0.53)
	pivot.rotation.x = deg_to_rad(10.0)
	car.add_child(pivot)
	box(pivot, Vector3(0, 0.3, 0), Vector3(0.54, 0.6, 0.15), fabric)
	box(pivot, Vector3(0, 0.56, -0.01), Vector3(0.44, 0.14, 0.14), fabric)  # shoulder taper
	box(pivot, Vector3(0, 0.32, -0.085), Vector3(0.33, 0.46, 0.03), insert)
	for dy in [0.16, 0.32, 0.48]:
		box(pivot, Vector3(0, dy, -0.102), Vector3(0.33, 0.008, 0.005), accent)
	for side in [-1.0, 1.0]:
		box(pivot, Vector3(side * 0.235, 0.3, -0.04), Vector3(0.09, 0.54, 0.18),
			bolster, Vector3(0, 0, deg_to_rad(-side * 8.0)))
	# Rear shell + map pocket (what the look-back / mirror sees).
	box(pivot, Vector3(0, 0.3, 0.085), Vector3(0.5, 0.58, 0.025), bolster)
	box(pivot, Vector3(0, 0.18, 0.1), Vector3(0.38, 0.24, 0.012), fabric)
	box(pivot, Vector3(0, 0.3, 0.108), Vector3(0.38, 0.016, 0.006), accent)
	# Insert side seams (vertical) so the insert reads as upholstery panels.
	for dx in [-0.11, 0.11]:
		box(pivot, Vector3(dx, 0.32, -0.102), Vector3(0.005, 0.46, 0.005), accent)
	# Seatbelt parked: strap hangs vertically along the outer side of the
	# backrest (unoccupied), buckle with red release at the inner cushion edge.
	var outer: float = signf(seat_x)
	box(pivot, Vector3(outer * 0.27, 0.34, -0.03), Vector3(0.045, 0.62, 0.008), dark)
	box(pivot, Vector3(outer * 0.27, 0.08, -0.05), Vector3(0.05, 0.09, 0.02), chrome)
	box(car, local_pos(seat_x - outer * 0.24, 0.74, cushion_fwd - 0.18),
		Vector3(0.05, 0.09, 0.07), dark)
	box(car, local_pos(seat_x - outer * 0.24, 0.79, cushion_fwd - 0.18),
		Vector3(0.035, 0.015, 0.045), unshaded(Color(0.75, 0.12, 0.1)))
	# Headrest on chrome posts, with insert + piping.
	for dx in [-0.09, 0.09]:
		cylinder(pivot, Vector3(dx, 0.65, 0.01), 0.012, 0.16, chrome)
	box(pivot, Vector3(0, 0.78, 0.01), Vector3(0.27, 0.19, 0.11), fabric)
	box(pivot, Vector3(0, 0.78, -0.055), Vector3(0.18, 0.12, 0.025), insert)
	box(pivot, Vector3(0, 0.88, 0.01), Vector3(0.27, 0.008, 0.11), accent)

# Door card: two-tone panels, armrest with switch pack, pull handle, speaker,
# pocket line. side = -1 left / +1 right; fwd_c = panel centre.
func _build_door_card(car: Node3D, side: float, width: float, fwd_c: float, m: Dictionary) -> void:
	var x_panel: float = side * (width * 0.5 - 0.1)
	var x_in: float = side * (width * 0.5 - 0.135)
	box(car, local_pos(x_panel, 0.88, fwd_c), Vector3(0.04, 0.24, 1.2), m["interior"])
	box(car, local_pos(x_panel, 0.71, fwd_c), Vector3(0.04, 0.16, 1.2), m["fabric"])
	box(car, local_pos(x_panel, 0.52, fwd_c), Vector3(0.04, 0.24, 1.2), m["dash"])
	box(car, local_pos(x_in, 0.63, fwd_c), Vector3(0.03, 0.01, 1.1), m["accent"])
	# Armrest + lighter top pad + window switch pack at its front end.
	box(car, local_pos(side * (width * 0.5 - 0.16), 0.8, fwd_c - 0.05),
		Vector3(0.09, 0.06, 0.62), m["dash"])
	box(car, local_pos(side * (width * 0.5 - 0.16), 0.835, fwd_c - 0.05),
		Vector3(0.085, 0.015, 0.6), m["interior"])
	box(car, local_pos(side * (width * 0.5 - 0.16), 0.845, fwd_c + 0.2),
		Vector3(0.07, 0.012, 0.16), m["dark"])
	for i in range(3):
		box(car, local_pos(side * (width * 0.5 - 0.16), 0.853, fwd_c + 0.15 + float(i) * 0.05),
			Vector3(0.035, 0.006, 0.03), m["chrome"])
	# Pull handle with dark recess behind it.
	box(car, local_pos(x_in, 0.93, fwd_c + 0.38), Vector3(0.03, 0.07, 0.3), m["dark"])
	box(car, local_pos(side * (width * 0.5 - 0.155), 0.93, fwd_c + 0.38),
		Vector3(0.035, 0.035, 0.24), m["chrome"])
	# Speaker (concentric cylinders) + door pocket line.
	cylinder(car, local_pos(x_in, 0.52, fwd_c + 0.42), 0.095, 0.03, m["dark"],
		Vector3(0, 0, PI * 0.5))
	cylinder(car, local_pos(side * (width * 0.5 - 0.145), 0.52, fwd_c + 0.42), 0.06, 0.032,
		m["interior"], Vector3(0, 0, PI * 0.5))
	box(car, local_pos(x_in, 0.42, fwd_c - 0.1), Vector3(0.025, 0.03, 0.8), m["dark"])

func _build_car() -> Node3D:
	var d: Dictionary = car_data["dimensions_m"]
	var length: float = float(d["length_m"])
	var width: float = float(d["width_m"])
	var height: float = float(d["height_m"])
	var wheelbase: float = float(d["wheelbase_m"])
	var front_over: float = float(d["front_overhang_m"])
	var rear_over: float = float(d["rear_overhang_m"])
	var track_front: float = float(d["track_front_m"])
	var track_rear: float = float(d["track_rear_m"])
	var tire_r: float = float(d["tire_radius_m"])
	var tire_w: float = float(d["tire_width_m"])
	var front_bumper: float = wheelbase + front_over   # forward from rear axle
	var centre_fwd: float = (front_bumper - rear_over) * 0.5

	var car := Node3D.new()
	car.name = "Car"
	var body_mat := mat(Color(0.16, 0.28, 0.45), 0.35)
	var dark := mat(Color(0.12, 0.12, 0.14), 0.9)
	# Interior palette: deliberately separated values/hues so primitive shapes
	# stay readable under flat llvmpipe lighting (warm inserts vs cool fabric
	# vs dark dash vs light headliner trim).
	var interior := mat(Color(0.42, 0.43, 0.46), 0.95)
	var trim := mat(Color(0.74, 0.72, 0.68), 0.95)  # pillar / headliner trim, light like a real cabin
	var dash_mat := mat(Color(0.27, 0.27, 0.3), 0.9)
	var dash_top := mat(Color(0.34, 0.34, 0.38), 0.95)
	var seat_mat := mat(Color(0.52, 0.55, 0.61), 0.98)
	var seat_insert := mat(Color(0.64, 0.61, 0.56), 0.98)  # warm centre inserts
	var seat_bolster := mat(Color(0.35, 0.37, 0.44), 0.98)
	var accent := mat(Color(0.52, 0.48, 0.43), 0.9)  # stitching / piping
	var chrome := mat(Color(0.75, 0.78, 0.82), 0.35)
	var carpet := mat(Color(0.17, 0.19, 0.25), 1.0)
	var body_light := mat(Color(0.2, 0.33, 0.52), 0.35)
	var cabin_paint := mat(Color(0.16, 0.28, 0.45), 0.35)  # roof/mirror housings: kept when GLB lower body attaches
	var body_seam := mat(Color(0.13, 0.24, 0.4), 0.6)
	var mats := {"fabric": seat_mat, "insert": seat_insert, "bolster": seat_bolster,
		"accent": accent, "chrome": chrome, "dark": dark, "interior": interior,
		"trim": trim, "dash": dash_mat}
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.6, 0.8, 0.9, 0.16)
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# Lower body: full length/width silhouette, top at beltline ~0.98 m, but the
	# cabin is hollow (floor + door panels) so the interior reads correctly.
	var front_clip_len: float = front_bumper - 2.35
	box(car, local_pos(0, 0.5, 2.35 + front_clip_len * 0.5), Vector3(width, 0.72, front_clip_len), body_mat)
	var rear_clip_len: float = -0.35 + rear_over
	box(car, local_pos(0, 0.58, -rear_over + rear_clip_len * 0.5), Vector3(width, 0.8, rear_clip_len), body_mat)
	for side in [-1.0, 1.0]:
		box(car, local_pos(side * (width * 0.5 - 0.04), 0.58, 1.0), Vector3(0.08, 0.8, 2.7), body_mat)
		_build_door_card(car, side, width, 1.35, mats)   # front door
		_build_door_card(car, side, width, 0.28, mats)   # rear door
	box(car, local_pos(0, 0.42, 1.0), Vector3(width * 0.92, 0.08, 2.7), carpet)
	# Floor mats with accent borders + driver pedals (look-down readability).
	for mx in [-0.38, 0.38]:
		box(car, local_pos(mx, 0.465, 1.55), Vector3(0.46, 0.012, 0.6), interior)
		box(car, local_pos(mx, 0.472, 1.55), Vector3(0.4, 0.006, 0.54), carpet)
	for px in [0.3, 0.44]:
		box(car, local_pos(px, 0.56, 2.02), Vector3(0.09, 0.2, 0.03), dark,
			Vector3(deg_to_rad(-28.0), 0, 0))
	# Bonnet (estimate shape, Sienta-class tall minivan): short and sloping down
	# from the cowl (fwd 2.42, y 1.02) to a low nose (fwd 3.50, y 0.85), in two
	# segments so the leading edge drops away. Eye at y 1.29 sees the nose edge
	# ~14 deg below horizontal, i.e. low in the calibrated forward view.
	# NOTE: slope sign matters - with Godot -Z forward, nose-down is negative
	# rotation.x (see sloped_panel). The previous +7 deg panel rose to the nose.
	sloped_panel(car, 0, width * 0.88, 0.05, 2.40, 1.03, 3.02, 0.96, body_mat)
	sloped_panel(car, 0, width * 0.84, 0.05, 3.02, 0.96, 3.50, 0.85, body_mat)
	# Fender shoulders either side of the bonnet, slightly lower than its centre.
	for side in [-1.0, 1.0]:
		sloped_panel(car, side * (width * 0.5 - 0.09), 0.18, 0.05, 2.40, 0.99, 3.45, 0.83, body_mat)
	# Hood surface reading: centre panel slightly lighter, pressed crease lines,
	# dark shut-line seams at the edges, fender-top highlights, nose edge strip.
	# Without these the hood is one flat blue slab in the forward view.
	for side in [-1.0, 1.0]:
		sloped_panel(car, side * 0.44, 0.01, 0.002, 2.42, 1.056, 3.02, 0.988, body_seam)
		sloped_panel(car, side * 0.44, 0.01, 0.002, 3.02, 0.986, 3.46, 0.88, body_seam)
		sloped_panel(car, side * 0.3, 0.016, 0.002, 2.42, 1.056, 3.02, 0.988, body_light)
		sloped_panel(car, side * 0.3, 0.016, 0.002, 3.02, 0.986, 3.46, 0.88, body_light)
		sloped_panel(car, side * (width * 0.5 - 0.1), 0.014, 0.004, 2.42, 1.018, 3.44, 0.858, body_seam)
		sloped_panel(car, side * (width * 0.5 - 0.09), 0.07, 0.004, 2.42, 1.016, 3.44, 0.856, body_light)
	box(car, local_pos(0, 0.862, 3.49), Vector3(width * 0.8, 0.018, 0.035), body_light)
	# Cowl panel + parked wipers at the windshield base.
	box(car, local_pos(0, 1.0, 2.38), Vector3(width * 0.9, 0.05, 0.16), dark)
	for side in [-1.0, 1.0]:
		box(car, local_pos(side * 0.38, 1.015, 2.36), Vector3(0.55, 0.012, 0.025), dark,
			Vector3(0, deg_to_rad(side * 6.0), 0))
	# Cabin: roof slab, pillars, door tops, rear panel. No solid box: the eye is inside.
	# Windshield/A-pillar geometry (photo-estimated, docs/research-sienta-dimensions.md):
	# glass base at the cowl (fwd 2.42, y 1.03), header at fwd 2.02, y 1.60, i.e.
	# rake atan(0.40/0.57) = 35 deg from vertical, TOP REARWARD like a real car.
	# (The previous -24 deg rotation leaned the top FORWARD in Godot's -Z-forward
	# frame, which put a huge beige slab across the door-mirror sightline.)
	var cabin_front: float = 2.35  # A-pillar base / dash front reference
	var cabin_rear: float = -0.35
	var roof_front: float = 2.08
	var roof_len: float = roof_front - cabin_rear
	var roof_centre: float = (roof_front + cabin_rear) * 0.5
	var cabin_len: float = cabin_front - cabin_rear
	var cabin_centre: float = (cabin_front + cabin_rear) * 0.5
	box(car, local_pos(0, height - 0.04, roof_centre), Vector3(width * 0.94, 0.08, roof_len), cabin_paint)
	# Headliner + windshield header: the band you see above the glass when you look up/forward.
	box(car, local_pos(0, height - 0.1, roof_centre), Vector3(width * 0.9, 0.04, roof_len * 0.96), trim)
	box(car, local_pos(0, 1.59, 2.04), Vector3(width * 0.92, 0.12, 0.09),
		trim, Vector3(deg_to_rad(35.0), 0, 0))
	box(car, local_pos(0, height + 0.005, roof_centre + 0.55), Vector3(width * 0.8, 0.02, 0.7), mat(Color(0.1, 0.16, 0.24), 0.25))
	# Sun visors.
	for side in [-1.0, 1.0]:
		box(car, local_pos(side * 0.42, 1.56, 1.96), Vector3(0.55, 0.015, 0.16),
			trim, Vector3(deg_to_rad(-78.0), 0, 0))
	# A-pillars (raked, top rearward), B/C pillars (vertical). Real blind spots,
	# but the door mirror must stay visible past the pillar: MXP10 mounts the
	# mirror on the door panel (fwd ~2.18, ahead of the door-glass front edge) with a triangular quarter window
	# between pillar and mirror, leaving a sight gap (press/owner reports).
	# From the eye (x 0.38, fwd 1.55): right pillar centre ~29 deg right at
	# mirror height, right mirror centre ~46 deg right / 12 deg down, so the
	# mirror clears the pillar by ~17 deg; left mirror ~69 deg left vs left
	# pillar ~59 deg. Pillar trim ~60x100 mm (class estimate, unpublished).
	for side in [-1.0, 1.0]:
		var x: float = side * (width * 0.5 - 0.075)
		# Base (fwd 2.34, y 0.98) to top (fwd 1.98, y 1.62): centre fwd 2.16,
		# y 1.30, length 0.73, rake 29 deg from vertical (top rearward =
		# POSITIVE rotation.x), top pulled slightly inboard (rotation.z).
		box(car, local_pos(x, 1.3, 2.16), Vector3(0.05, 0.78, 0.075),
			trim, Vector3(deg_to_rad(29.0), 0, deg_to_rad(side * 5.0)))
		# B-pillar just behind the front seats, C-pillar at the rear.
		box(car, local_pos(x, 1.3, 1.02), Vector3(0.07, 0.74, 0.09), trim)
		box(car, local_pos(x, 1.3, cabin_rear + 0.12), Vector3(0.09, 0.74, 0.16), trim)
		# Door upper frame rail (from A-pillar top rearward) + window sill trim.
		box(car, local_pos(x, height - 0.12, roof_centre), Vector3(0.09, 0.09, roof_len), trim)
		box(car, local_pos(x, 0.99, cabin_centre), Vector3(0.09, 0.06, cabin_len), trim)
		# Triangular quarter window ahead of the front door glass, between the
		# A-pillar diagonal, the beltline and the door frame front edge.
		triangle_panel(car, side * (width * 0.5 - 0.03),
			[[2.30, 1.01], [1.90, 1.01], [1.90, 1.52]], glass)
		# Quarter-window rear frame bar (front edge of the door glass).
		box(car, local_pos(side * (width * 0.5 - 0.025), 1.28, 1.90),
			Vector3(0.03, 0.58, 0.035), dark)
	# Windshield + rear glass + side glass (very light tint).
	# Windshield centre fwd 2.22, y 1.32, slope length 0.70, rake +35 deg
	# (top rearward); ~1300 mm wide opening (sunshade fitment estimate).
	box(car, local_pos(0, 1.32, 2.22), Vector3(1.30, 0.72, 0.02),
		glass, Vector3(deg_to_rad(35.0), 0, 0))
	box(car, local_pos(0, 1.3, cabin_rear + 0.04), Vector3(width * 0.88, 0.66, 0.02), glass)
	for side in [-1.0, 1.0]:
		# Front door glass (fwd 1.92..1.06) and rear side glass (0.98..-0.20),
		# split at the B-pillar instead of one slab running into the A-pillar.
		box(car, local_pos(side * (width * 0.5 - 0.03), 1.3, 1.49),
			Vector3(0.02, 0.62, 0.86), glass)
		box(car, local_pos(side * (width * 0.5 - 0.03), 1.3, 0.39),
			Vector3(0.02, 0.62, 1.18), glass)
	# Dashboard: sloped top pad (cowl y 1.00 down to y 0.93 toward the cabin),
	# recessed lower body, passenger shelf, vents strip, angled centre stack.
	# Top edge sits ~20 deg below the eye's horizontal, so forward view shows
	# only its edge; looking down reveals the shaping instead of a box face.
	sloped_panel(car, 0, width * 0.9, 0.05, 2.42, 1.0, 2.04, 0.93, dash_top)
	box(car, local_pos(0, 0.78, 2.2), Vector3(width * 0.9, 0.3, 0.3), dash_mat)
	box(car, local_pos(-0.42, 0.9, 2.06), Vector3(0.62, 0.04, 0.2), interior)  # passenger shelf
	box(car, local_pos(0, 0.9, 2.05), Vector3(width * 0.86, 0.05, 0.03), dark)  # vents strip
	# Cabin-face detail so the dash is not a blank slab when looking left/down:
	# glovebox door (passenger side), trim strip, knee bolster shadow gap.
	box(car, local_pos(-0.42, 0.74, 2.04), Vector3(0.62, 0.3, 0.02), interior)
	box(car, local_pos(-0.42, 0.86, 2.03), Vector3(0.3, 0.03, 0.02), dark)
	box(car, local_pos(0, 0.84, 2.04), Vector3(width * 0.86, 0.035, 0.02), trim)
	box(car, local_pos(0.42, 0.72, 2.04), Vector3(0.55, 0.26, 0.02), dash_mat)
	# Dash-top reading: stitch line along the rear edge, defroster slots,
	# passenger airbag seam, so the top pad is a shaped surface, not a slab.
	box(car, local_pos(0, 0.942, 2.045), Vector3(width * 0.86, 0.008, 0.016), accent)
	for i in range(6):
		box(car, local_pos(-0.6 + float(i) * 0.24, 1.012, 2.34),
			Vector3(0.15, 0.006, 0.035), dark, Vector3(deg_to_rad(10.0), 0, 0))
	sloped_panel(car, -0.42, 0.5, 0.006, 2.3, 1.008, 2.12, 0.975, dash_mat)
	# Air vents with slats: both dash ends + centre pair.
	for vx in [-0.68, -0.12, 0.12, 0.68]:
		box(car, local_pos(vx, 0.905, 2.035), Vector3(0.15, 0.07, 0.025), dark)
		for i in range(3):
			box(car, local_pos(vx, 0.885 + float(i) * 0.02, 2.02),
				Vector3(0.13, 0.006, 0.008), chrome)
	# Instrument cluster: small hood + display face, in front of the driver.
	sloped_panel(car, eye_x_hint(car_data), 0.36, 0.04, 2.3, 1.03, 2.12, 0.99, dash_mat)
	box(car, local_pos(eye_x_hint(car_data), 0.97, 2.1), Vector3(0.3, 0.12, 0.02),
		unshaded(Color(0.1, 0.2, 0.3)), Vector3(deg_to_rad(12.0), 0, 0))
	# Centre stack: display on a stalk + angled control panel below it.
	box(car, local_pos(0, 1.05, 2.18), Vector3(0.26, 0.15, 0.03), unshaded(Color(0.08, 0.14, 0.2)))
	box(car, local_pos(0, 0.88, 2.08), Vector3(0.34, 0.22, 0.04), interior,
		Vector3(deg_to_rad(18.0), 0, 0))
	# Cluster dials: left tachometer, right speedometer, both with live needles.
	for dx in [-0.085, 0.085]:
		cylinder(car, local_pos(eye_x_hint(car_data) + dx, 0.975, 2.088), 0.037, 0.012,
			chrome, Vector3(PI * 0.5, 0, 0))
		cylinder(car, local_pos(eye_x_hint(car_data) + dx, 0.975, 2.082), 0.031, 0.014,
			unshaded(Color(0.16, 0.26, 0.36)), Vector3(PI * 0.5, 0, 0))
		var pivot := Node3D.new()
		pivot.position = local_pos(eye_x_hint(car_data) + dx, 0.975, 2.072)
		car.add_child(pivot)
		box(pivot, Vector3(0, 0.012, 0), Vector3(0.005, 0.026, 0.004),
			unshaded(Color(0.95, 0.45, 0.1)))
		cylinder(pivot, Vector3.ZERO, 0.006, 0.006, chrome, Vector3(PI * 0.5, 0, 0))
		if dx < 0.0:
			cluster_tach_needle = pivot
		else:
			cluster_speed_needle = pivot
	# Digital speed readout in the cluster (gear stays prominent on the HUD).
	cluster_speed_label = Label3D.new()
	cluster_speed_label.text = "0"
	cluster_speed_label.font_size = 64
	cluster_speed_label.pixel_size = 0.00045
	cluster_speed_label.modulate = Color(0.9, 0.97, 1.0)
	cluster_speed_label.outline_size = 8
	cluster_speed_label.position = local_pos(eye_x_hint(car_data), 1.018, 2.07)
	car.add_child(cluster_speed_label)
	# Centre screen UI: map-ish lines + route, so it reads as a display.
	box(car, local_pos(-0.05, 1.05, 2.162), Vector3(0.006, 0.13, 0.004),
		unshaded(Color(0.55, 0.7, 0.8)))
	box(car, local_pos(0.02, 1.02, 2.162), Vector3(0.2, 0.006, 0.004),
		unshaded(Color(0.55, 0.7, 0.8)))
	box(car, local_pos(0.03, 1.07, 2.16), Vector3(0.14, 0.007, 0.004),
		unshaded(Color(0.95, 0.55, 0.15)), Vector3(0, 0, deg_to_rad(24.0)))
	# Climate knobs + hazard button on the centre stack.
	for dx in [-0.1, 0.1]:
		cylinder(car, local_pos(dx, 0.82, 2.045), 0.036, 0.03, chrome,
			Vector3(PI * 0.5, 0, 0))
	box(car, local_pos(0, 0.93, 2.03), Vector3(0.035, 0.025, 0.02),
		unshaded(Color(0.8, 0.12, 0.1)))
	# Steering column shroud between wheel and dash.
	box(car, local_pos(eye_x_hint(car_data), 0.9, eye_fwd_hint(car_data) + 0.62),
		Vector3(0.13, 0.09, 0.2), dash_mat, Vector3(deg_to_rad(-14.0), 0, 0))
	# Centre console: body, bridge to dash, shifter with gate plate, cupholders,
	# handbrake, armrest lid. Top ~0.76 m, below the cushion sightline.
	box(car, local_pos(0, 0.58, 1.36), Vector3(0.24, 0.32, 0.82), dash_mat)
	box(car, local_pos(0, 0.7, 1.84), Vector3(0.26, 0.42, 0.2), dash_mat)
	box(car, local_pos(0, 0.75, 1.36), Vector3(0.22, 0.025, 0.78), interior)
	box(car, local_pos(0, 0.766, 1.64), Vector3(0.15, 0.012, 0.27), dark)  # gate plate
	box(car, local_pos(-0.02, 0.774, 1.64), Vector3(0.018, 0.006, 0.22), chrome)  # slot
	for i in range(4):  # P R N D markers beside the slot
		box(car, local_pos(0.035, 0.774, 1.73 - float(i) * 0.06),
			Vector3(0.028, 0.006, 0.02), unshaded(Color(0.9, 0.9, 0.9)))
	cylinder(car, local_pos(-0.02, 0.85, 1.68), 0.013, 0.18, chrome,
		Vector3(deg_to_rad(14.0), 0, 0))
	box(car, local_pos(-0.02, 0.95, 1.705), Vector3(0.055, 0.075, 0.095), dark)
	box(car, local_pos(-0.02, 0.99, 1.705), Vector3(0.045, 0.012, 0.08), chrome)
	for cx in [-0.058, 0.058]:  # cupholders: rim + dark well
		cylinder(car, local_pos(cx, 0.764, 1.32), 0.05, 0.01, chrome)
		cylinder(car, local_pos(cx, 0.768, 1.32), 0.042, 0.012, dark)
	# Handbrake lever on the driver side of the console + armrest lid behind.
	box(car, local_pos(0.09, 0.8, 1.08), Vector3(0.035, 0.04, 0.3), dark,
		Vector3(deg_to_rad(-16.0), 0, 0))
	box(car, local_pos(0, 0.78, 0.98), Vector3(0.24, 0.05, 0.3), seat_bolster)
	box(car, local_pos(0, 0.808, 0.98), Vector3(0.2, 0.008, 0.26), seat_insert)
	var eye: Dictionary = car_data["eye_point_m"]
	var eye_x: float = float(eye["eye_lateral_m"])
	var eye_fwd: float = float(eye["eye_forward_from_rear_axle_m"])
	for seat_x in [eye_x, -eye_x]:
		_build_front_seat(car, seat_x, eye_fwd, mats)
	# Rear bench + three headrests + parcel shelf, so reversing look-back sees
	# seat backs/headrests framed by the rear glass instead of empty space.
	box(car, local_pos(0, 0.82, 0.05), Vector3(width * 0.85, 0.48, 0.18), seat_mat)
	box(car, local_pos(0, 0.6, 0.32), Vector3(width * 0.85, 0.14, 0.45), seat_mat)
	for hx in [-0.45, 0.0, 0.45]:
		box(car, local_pos(hx, 0.82, 0.15), Vector3(0.36, 0.36, 0.025), seat_insert)
		box(car, local_pos(hx, 0.685, 0.34), Vector3(0.36, 0.02, 0.36), seat_insert)
		for dx in [-0.07, 0.07]:
			cylinder(car, local_pos(hx + dx, 1.08, 0.0), 0.011, 0.1, chrome)
		box(car, local_pos(hx, 1.18, 0.0), Vector3(0.24, 0.16, 0.09), seat_mat)
		box(car, local_pos(hx, 1.18, 0.05), Vector3(0.16, 0.1, 0.02), seat_insert)
	box(car, local_pos(0, 0.98, -0.2), Vector3(width * 0.86, 0.04, 0.3), interior)
	# Rear window frame: header, sill and thick D-pillars around the rear glass.
	box(car, local_pos(0, 1.56, cabin_rear + 0.02), Vector3(width * 0.92, 0.14, 0.07), trim)
	box(car, local_pos(0, 1.0, cabin_rear + 0.02), Vector3(width * 0.92, 0.08, 0.07), trim)
	for side in [-1.0, 1.0]:
		box(car, local_pos(side * (width * 0.5 - 0.07), 1.3, cabin_rear + 0.02),
			Vector3(0.14, 0.66, 0.07), trim)
	# Steering wheel (right-hand drive), torus + spokes, tilts toward driver.
	steering_wheel_node = Node3D.new()
	steering_wheel_node.position = local_pos(eye_x, 0.98, eye_fwd + 0.46)
	steering_wheel_node.rotation.x = deg_to_rad(-18.0)
	car.add_child(steering_wheel_node)
	var torus := MeshInstance3D.new()
	var torus_mesh := TorusMesh.new()
	torus_mesh.inner_radius = 0.168
	torus_mesh.outer_radius = 0.186  # ~372 mm stock wheel (aftermarket listing)
	torus_mesh.material = mat(Color(0.28, 0.28, 0.32), 0.8)
	torus.mesh = torus_mesh
	torus.rotation.x = PI * 0.5  # TorusMesh lies flat (XZ); stand it up facing the driver
	steering_wheel_node.add_child(torus)
	box(steering_wheel_node, Vector3.ZERO, Vector3(0.335, 0.04, 0.035), mat(Color(0.4, 0.4, 0.44), 0.7))
	box(steering_wheel_node, Vector3(0, 0, 0.01), Vector3(0.11, 0.085, 0.045), mat(Color(0.3, 0.3, 0.34), 0.7))
	cylinder(steering_wheel_node, Vector3(0, 0, 0.035), 0.022, 0.008, chrome, Vector3(PI * 0.5, 0, 0))
	box(steering_wheel_node, Vector3(0, -0.09, 0), Vector3(0.045, 0.17, 0.035), mat(Color(0.4, 0.4, 0.44), 0.7))
	# Column stalks, Japanese RHD convention: indicator on the RIGHT of the
	# column (push down = left turn, up = right turn), wiper on the LEFT.
	box(car, local_pos(eye_x + 0.2, 0.94, eye_fwd + 0.4), Vector3(0.16, 0.025, 0.025), dark)
	box(car, local_pos(eye_x - 0.2, 0.94, eye_fwd + 0.4), Vector3(0.16, 0.025, 0.025), dark)
	# Soft cabin fill light so the interior is not pitch black (daylight through glass).
	# Daylight fill through the glass: front + rear dome fills so the cabin
	# reads as shapes instead of murky dark grey under software rendering.
	for spec in [[1.35, 0.55], [0.15, 0.4]]:
		var cabin_light := OmniLight3D.new()
		cabin_light.position = local_pos(0, 1.48, spec[0])
		cabin_light.light_energy = spec[1]
		cabin_light.light_color = Color(1.0, 0.96, 0.9)
		cabin_light.omni_range = 3.2
		cabin_light.shadow_enabled = false
		car.add_child(cabin_light)
		cabin_lights.append(cabin_light)
	# Mirror housings (the actual mirror images are SubViewport cameras, see _build_mirrors).
	box(car, local_pos(0, 1.48, 2.02), Vector3(0.24, 0.07, 0.03), dark)
	for side in [-1.0, 1.0]:
		# Door-panel mounted (MXP10), centre +-0.90 (overall width incl.
		# mirrors ~2.00 m, official), fwd 2.05 so it clears the A-pillar.
		box(car, local_pos(side * 0.90, 1.14, 2.18), Vector3(0.2, 0.13, 0.06), cabin_paint)
		box(car, local_pos(side * 0.83, 1.08, 2.14), Vector3(0.12, 0.05, 0.05), cabin_paint)  # stalk
	# Lamps: indicators (front/rear, both sides), brake lamps, headlamps.
	var box_lamps: Array = []  # hidden when the GLB exterior is attached
	for side in [-1.0, 1.0]:
		var key: String = "left" if side < 0.0 else "right"
		# Note: car's left is x negative in data coordinates (x = right).
		var front_lamp := box(car, local_pos(side * (width * 0.5 - 0.14), 0.73, front_bumper - 0.02),
			Vector3(0.24, 0.1, 0.04), unshaded(Color(0.45, 0.25, 0.05)))
		var rear_lamp := box(car, local_pos(side * (width * 0.5 - 0.14), 0.92, -rear_over + 0.02),
			Vector3(0.24, 0.1, 0.04), unshaded(Color(0.45, 0.25, 0.05)))
		indicator_lamps[key] = [front_lamp, rear_lamp]
		var head_box := box(car, local_pos(side * (width * 0.5 - 0.32), 0.72, front_bumper - 0.02),
			Vector3(0.3, 0.12, 0.04), unshaded(Color(0.9, 0.92, 0.85)))
		box_lamps.append(head_box)
		headlamp_meshes.append(head_box)
		var brake := box(car, local_pos(side * (width * 0.5 - 0.38), 0.92, -rear_over + 0.02),
			Vector3(0.26, 0.11, 0.04), unshaded(Color(0.4, 0.05, 0.05)))
		brake_lamps.append(brake)
	# Wheels.
	var wheel_mat := mat(Color(0.08, 0.08, 0.09), 0.95)
	var hub_mat := mat(Color(0.65, 0.67, 0.7), 0.4)
	for axle_fwd in [wheelbase, 0.0]:
		for side in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = local_pos(side * (track_front if axle_fwd > 0.0 else track_rear) * 0.5, tire_r, axle_fwd)
			car.add_child(pivot)
			var spinner := Node3D.new()
			pivot.add_child(spinner)
			cylinder(spinner, Vector3.ZERO, tire_r, tire_w, wheel_mat, Vector3(0, 0, PI * 0.5))
			cylinder(spinner, Vector3(side * tire_w * 0.51, 0, 0), tire_r * 0.55, 0.02, hub_mat, Vector3(0, 0, PI * 0.5))
			for k in range(5):  # spokes, so spin/steer reads from outside
				box(spinner, Vector3(side * tire_w * 0.56, 0, 0),
					Vector3(0.02, tire_r * 1.02, 0.05), hub_mat,
					Vector3(deg_to_rad(float(k) * 72.0), 0, 0))
			wheel_spinners.append(spinner)
			if axle_fwd > 0.0:
				front_wheel_pivots.append(pivot)
	_attach_bob_exterior(car, [body_mat, body_light, body_seam], box_lamps)
	return car

# Bob GLB (assets/sienta_class.glb, source assets/sienta_class.sculta
# via assets/gen_sienta_class.py) as the exterior visual layer. The GLB
# is in sim data coordinates (origin = rear-axle centre at ground,
# x = metres forward, y = up, z = right), so the only transform is the
# axis conversion to Godot local (x = right, y = up, z = -forward):
# rotate +90 deg about Y. No scale/offset: body 4.26 x 1.695 x 1.695 m.
# Only the GLB lower body + grille/lamps/door detail are shown
# (prototype finding: GLB upper body is worse than the sim's calibrated
# cabin; GLB dash too high). The cabin opening is cut into the body
# loft in the model script, so no deck buries the interior; sim cabin, A-pillars,
# mirror housings/quads, cluster, steering wheel and
# steering/spinning wheels stay functional and unblocked from the eye
# point. Indicator/brake lamp logic is re-pointed at the GLB lamp
# nodes. Box lower-body/hood meshes (identified by material) are
# hidden; cabin paint (roof/mirror housings) uses a separate material
# instance so it survives. --no-glb keeps the old box car.
func _attach_bob_exterior(car: Node3D, exterior_mats: Array, box_lamps: Array) -> void:
	if "--no-glb" in OS.get_cmdline_user_args():
		return
	var ps: PackedScene = load("res://assets/sienta_class.glb")
	if ps == null:
		push_warning("sienta_class.glb failed to load; keeping box body")
		return
	var glb: Node3D = ps.instantiate()
	glb.name = "BobSienta"
	glb.rotation_degrees.y = 90.0
	car.add_child(glb)
	# Lower body + grille/lamps/door detail only (prototype finding):
	# GLB glass/roof/pillars/mirrors/dash/seats/steering/wheels hidden,
	# sim cabin/A-pillars/mirror housings+quads/cluster kept.
	var hide: Array[String] = ["dash", "seatDriver", "seatDriverBack",
		"seatPass", "seatPassBack", "wheel_steer", "glass", "roof",
		"railL", "railR", "pillarAL", "pillarAR", "pillarBL", "pillarBR",
		"pillarCL", "pillarCR", "mirrorL", "mirrorR", "mirrorStalkL",
		"mirrorStalkR", "mirrorBaseL", "mirrorBaseR"]
	for i in range(4):
		hide.append_array(["wheel%d" % i, "rim%d" % i, "hub%d" % i])
		for k in range(5):
			hide.append("spoke%d_%d" % [i, k])
	for child in glb.get_children():
		if child.name in hide and child is Node3D:
			(child as Node3D).visible = false
	# Functional lamps now live on the GLB (left = +y in model script,
	# which the exporter maps to the car's left). _update_lamps() drives
	# these via material_override exactly as it did the box lamps.
	var ind_l := glb.get_node_or_null("indicatorFL")
	var ind_r := glb.get_node_or_null("indicatorFR")
	var ind_rl := glb.get_node_or_null("indicatorRL")
	var ind_rr := glb.get_node_or_null("indicatorRR")
	var head_l := glb.get_node_or_null("headL")
	var head_r := glb.get_node_or_null("headR")
	if head_l != null and head_r != null:
		headlamp_meshes = [head_l, head_r]
	var brk_l := glb.get_node_or_null("brakeL")
	var brk_r := glb.get_node_or_null("brakeR")
	for old in box_lamps:
		(old as Node3D).visible = false
	if ind_l != null and ind_r != null and brk_l != null and brk_r != null:
		for key in indicator_lamps.keys():
			for old in indicator_lamps[key]:
				(old as Node3D).visible = false
		for old in brake_lamps:
			(old as Node3D).visible = false
		indicator_lamps["left"] = [ind_l, ind_rl]
		indicator_lamps["right"] = [ind_r, ind_rr]
		brake_lamps = [brk_l, brk_r]
	# Hide the box-body exterior (not the GLB, added after this scan's
	# targets were built; GLB meshes use imported materials, never the
	# sim's exterior_mats, so a plain recursive scan is safe).
	var stack: Array[Node] = [car]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0 \
					and mi.mesh.surface_get_material(0) in exterior_mats:
				mi.visible = false
	print("Bob exterior attached: ", glb.get_child_count(), " GLB parts")

func _build_cameras() -> void:
	driver_camera = Camera3D.new()
	driver_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	driver_camera.near = 0.03
	driver_camera.far = 500.0
	add_child(driver_camera)
	driver_camera.current = true
	overhead_camera = Camera3D.new()
	overhead_camera.fov = 50.0
	overhead_camera.far = 500.0
	add_child(overhead_camera)

func calibrated_vfov() -> float:
	return rad_to_deg(2.0 * atan((display_height_m * 0.5) / viewing_distance_m))

func horizontal_fov(vfov_deg: float) -> float:
	var size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = size.x / maxf(size.y, 1.0)
	if size.x < 100.0 or DisplayServer.get_name() == "headless":
		aspect = 16.0 / 9.0  # headless self-test has no real window
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(vfov_deg) * 0.5) * aspect))

func vfov_for_hfov(hfov_deg: float) -> float:
	# Hor+ adaptation: horizontal FOV is the target; derive vertical from the
	# actual aspect so hFOV stays constant across 16:10 / 16:9 / ultrawide.
	var size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = size.x / maxf(size.y, 1.0)
	if size.x < 100.0 or DisplayServer.get_name() == "headless":
		aspect = 16.0 / 9.0
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(hfov_deg) * 0.5) / aspect))

func _apply_fov() -> void:
	# 標準 h65 (default, core field) / 校正 1:1 from display / 広角 h75 (small-
	# screen upper limit, never exceed). FOV is FIXED within a mode: it never
	# changes with speed (no tunnel-effect scaling, no speed FOV kick).
	if fov_mode == 1:
		driver_camera.fov = clampf(calibrated_vfov(), 5.0, 120.0)
	else:
		driver_camera.fov = vfov_for_hfov(FOV_MODE_HFOV[fov_mode])

func _save_display_cfg() -> void:
	display_cfg["display_height_m"] = display_height_m
	display_cfg["viewing_distance_m"] = viewing_distance_m
	display_cfg["fov_mode"] = fov_mode
	display_cfg["seat_fore_m"] = seat_fore_m
	display_cfg["seat_height_m"] = seat_height_m
	display_cfg["mirror_yaw_deg"] = mirror_yaw_deg
	display_cfg["mirror_pitch_deg"] = mirror_pitch_deg
	display_cfg["mirror_hud_size_mode"] = mirror_hud_size_mode
	var f := FileAccess.open(DISPLAY_CFG_LOCAL, FileAccess.WRITE)  # personal values only; never the tracked defaults
	if f:  # exported builds may be read-only; failing to persist is not fatal
		f.store_string(JSON.stringify(display_cfg, "\t") + "\n")

# ---------------------------------------------------------------- assists / HUD / mirrors

func _build_assists() -> void:
	# Training overlays only. Off by default; they never change the car or the view.
	for i in range(4):
		var s := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.07
		mesh.height = 0.14
		mesh.material = unshaded(Color(1.0, 0.2, 0.6))
		s.mesh = mesh
		s.visible = false
		add_child(s)
		corner_markers.append(s)
	path_mesh_instance = MeshInstance3D.new()
	var empty_path := ImmediateMesh.new()
	empty_path.surface_begin(Mesh.PRIMITIVE_LINES, unshaded(Color.CYAN))
	empty_path.surface_add_vertex(Vector3.ZERO)
	empty_path.surface_add_vertex(Vector3.ZERO)
	empty_path.surface_end()
	path_mesh_instance.mesh = empty_path
	path_mesh_instance.visible = false
	add_child(path_mesh_instance)

func corner_local_positions() -> Array[Vector3]:
	var d: Dictionary = car_data["dimensions_m"]
	var half_w: float = float(d["width_m"]) * 0.5
	var front: float = float(d["wheelbase_m"]) + float(d["front_overhang_m"])
	var rear: float = -float(d["rear_overhang_m"])
	return [
		Vector3(-half_w, 0.05, -front), Vector3(half_w, 0.05, -front),
		Vector3(-half_w, 0.05, -rear), Vector3(half_w, 0.05, -rear),
	]

func _update_assists() -> void:
	var corners: Array[Vector3] = corner_local_positions()
	for i in range(4):
		corner_markers[i].visible = assist_corners
		corner_markers[i].global_position = car_node.global_transform * corners[i]
	path_mesh_instance.visible = assist_path
	if not assist_path:
		return
	# Predicted path: simulate the same bicycle model 4 s ahead at current steering,
	# drawing centre + both front-corner trajectories.
	var im := ImmediateMesh.new()
	var material := unshaded(Color(0.2, 0.9, 1.0))
	var tracks: Array = [[], [], []]
	var pos: Vector3 = model.position
	var heading: float = model.heading
	var speed: float = model.speed if absf(model.speed) > 0.3 else (1.1 if model.gear() != "R" else -0.8)
	var dt: float = 0.1
	for step_i in range(41):
		var basis_y := Basis(Vector3.UP, heading)
		var pts: Array[Vector3] = [pos, pos + basis_y * corners[0], pos + basis_y * corners[1]]
		for t in range(3):
			tracks[t].append(pts[t] + Vector3(0, course_map.elevation_at(Vector2(pts[t].x, pts[t].z)) + 0.05, 0))
		var yaw_rate: float = speed / model.wheelbase * tan(model.steering_angle)
		var mid: float = heading + yaw_rate * dt * 0.5
		pos += Vector3(-sin(mid), 0, -cos(mid)) * speed * dt
		heading += yaw_rate * dt
	im.surface_begin(Mesh.PRIMITIVE_LINES, material)
	for t in range(3):
		var pts: Array = tracks[t]
		for i in range(pts.size() - 1):
			im.surface_add_vertex(pts[i])
			im.surface_add_vertex(pts[i + 1])
	im.surface_end()
	path_mesh_instance.mesh = im

func _panel(layer: CanvasLayer) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.08, 0.72)
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.corner_radius_bottom_left = 10
	style.corner_radius_bottom_right = 10
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)
	hud_panels.append(panel)
	return panel

func _build_hud() -> void:
	# Peripheral-dimming vignette (attention cue, N toggles, off by default).
	# Tunnel vision at speed is attention narrowing, not optics, so the camera
	# FOV never auto-narrows; this only dims the screen edges subtly.
	var vig_layer := CanvasLayer.new()
	vig_layer.layer = 1
	add_child(vig_layer)
	vignette_rect = ColorRect.new()
	vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = "shader_type canvas_item;\nuniform float strength : hint_range(0.0, 1.0) = 0.0;\nvoid fragment() { vec2 d = UV - vec2(0.5); float r = length(d * vec2(1.0, 1.4)); float a = smoothstep(0.32, 0.72, r) * strength; COLOR = vec4(0.0, 0.0, 0.0, a); }"
	var smat := ShaderMaterial.new()
	smat.shader = shader
	vignette_rect.material = smat
	vignette_rect.visible = false
	vig_layer.add_child(vignette_rect)
	# Peripheral motion cue bars (F4, training aid, off by default):
	# screen-edge glow on the side where a moving actor is in the
	# peripheral field (bearing 50-140 deg), compensating for the
	# small screen's missing peripheral vision (docs/vision.md).
	for side in range(2):
		var bar := ColorRect.new()
		bar.color = Color(1.0, 0.75, 0.2, 0.0)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vig_layer.add_child(bar)
		if side == 0:
			peripheral_left = bar
		else:
			peripheral_right = bar
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	# Bottom-left: big speed + AT gear indicator (P R N D, current highlighted).
	var dash := _panel(layer)
	var vbox := VBoxContainer.new()
	dash.add_child(vbox)
	speed_label = Label.new()
	speed_label.add_theme_font_size_override("font_size", 54)
	vbox.add_child(speed_label)
	var gear_row := HBoxContainer.new()
	gear_row.add_theme_constant_override("separation", 18)
	vbox.add_child(gear_row)
	for g in ["P", "R", "N", "D"]:
		var gl := Label.new()
		gl.text = g
		gl.add_theme_font_size_override("font_size", 54)
		gear_row.add_child(gl)
		gear_labels[g] = gl
	surface_label = Label.new()
	surface_label.add_theme_font_size_override("font_size", 26)
	vbox.add_child(surface_label)
	# ABS telltale (T-000013): amber while ABS is cycling, dim otherwise,
	# like a cluster lamp. Text form so it reads at any window size.
	abs_label = Label.new()
	abs_label.text = "ABS"
	abs_label.add_theme_font_size_override("font_size", 30)
	vbox.add_child(abs_label)
	hud_label = Label.new()
	hud_label.text = "ハンドル 0° 舵角 0.0°\nアクセル 0% ブレーキ 0%\n補助 四隅:off 予測進路:off 俯瞰:off"
	hud_label.add_theme_font_size_override("font_size", 22)
	vbox.add_child(hud_label)
	# Top-left: compact controls help (small footprint; H toggles).
	var help_panel := _panel(layer)
	var help_style := StyleBoxFlat.new()
	help_style.bg_color = Color(0.05, 0.06, 0.08, 0.55)
	help_style.set_corner_radius_all(8)
	help_style.content_margin_left = 10
	help_style.content_margin_right = 10
	help_style.content_margin_top = 6
	help_style.content_margin_bottom = 6
	help_panel.add_theme_stylebox_override("panel", help_style)
	help_label = Label.new()
	help_label.add_theme_font_size_override("font_size", 13)
	help_label.add_theme_constant_override("line_spacing", 1)
	help_label.text = "W/S アクセル/ブレーキ(Shift+S 急ブレーキ)  A/D ハンドル
S+F: D方向  S+R: P方向  Q/E ウインカー
X ハザード  Space サイドブレーキ
クリック→マウス首振り(Esc解除)\n[ ] クイックルック(短押し45°/長押し90°)
F1四隅 F2進路 F3俯瞰 F4周辺動態補助  I/K・U/J シート
C校正 G視野 N減光 V路面 Y交通量 Mミラー Bミラー大きさ
O時間帯 P天候 ;ライト 'ワイパー（左レバー）\n1/2/3ミラー選択(左/ルーム/右) Shift+矢印で角度 0リセット\nL自動復帰 Hヘルプ Tリセット"
	help_panel.add_child(help_label)
	# Centre-bottom message (shift refusals etc).
	message_label = Label.new()
	message_label.add_theme_font_size_override("font_size", 28)
	message_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	message_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	message_label.add_theme_constant_override("shadow_offset_x", 2)
	message_label.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(message_label)
	# Calibration panel (C).
	calib_panel = _panel(layer)
	calib_label = Label.new()
	calib_label.add_theme_font_size_override("font_size", 24)
	calib_panel.add_child(calib_label)
	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud()

func _layout_hud() -> void:
	# Layout from the actual visible size so fullscreen/Retina windows keep HUD and
	# mirrors anchored to the corners instead of 1280x720 pixel positions.
	var size: Vector2 = get_viewport().get_visible_rect().size
	if size.x < 100.0:
		size = Vector2(1280, 720)
	var u: float = clampf(size.y / 720.0, 0.75, 2.2)
	if peripheral_left:
		peripheral_left.position = Vector2(0, size.y * 0.22)
		peripheral_left.size = Vector2(14 * u, size.y * 0.56)
		peripheral_right.position = Vector2(size.x - 14 * u, size.y * 0.22)
		peripheral_right.size = Vector2(14 * u, size.y * 0.56)
	var dash_top: float = size.y * 0.55
	var help_bottom: float = 16 * u
	if hud_panels.size() >= 2:
		var dash: PanelContainer = hud_panels[0]
		dash.reset_size()
		dash.position = Vector2(16 * u, size.y - dash.size.y - 16 * u)
		dash_top = dash.position.y
		var help_panel: PanelContainer = hud_panels[1]
		help_panel.reset_size()
		help_panel.visible = show_help
		help_panel.position = Vector2(16 * u, 16 * u)
		help_bottom = help_panel.position.y + help_panel.size.y
	if message_label:
		message_label.reset_size()
		message_label.position = Vector2((size.x - message_label.size.x) * 0.5, size.y - 64 * u)
	if calib_panel:
		calib_panel.visible = show_calib
		calib_panel.reset_size()
		calib_panel.position = Vector2(16 * u, size.y * 0.34)
	# Mirrors: rear top-centre, door mirrors at left/right edges, mid-lower height.
	if mirror_rects.size() == 3:
		# Base rects at 720p-equivalent u=1: interior 360x110 (angular size
		# ~20.3x6.6 deg at standard h65 on 16:10, vs real mirror 21.0x6.2
		# from the eye: angular-matched), door 270x170 (~15.2x10.2 deg vs
		# real left 6.8x4.4 / right 11.6x7.5: an enlarged training aid).
		var factors: Array = MIRROR_HUD_SIZE_FACTORS[mirror_hud_size_mode]
		var rw: float = 360 * u * float(factors[0])
		mirror_rects[0].position = Vector2((size.x - rw) * 0.5, 10 * u)
		mirror_rects[0].size = Vector2(rw, 110 * u * float(factors[0]))
		# Fit door mirrors between help panel and speed/gear panel so they
		# never overlap either, whatever the window height.
		var mirror_top: float = help_bottom + 8 * u
		for i in [1, 2]:
			var dw: float = 270 * u * float(factors[i])
			var dh: float = minf(170 * u * float(factors[i]),
				maxf(50 * u, dash_top - 8 * u - mirror_top))
			mirror_rects[i].position = Vector2(12 * u if i == 1 else size.x - dw - 12 * u, mirror_top)
			mirror_rects[i].size = Vector2(dw, dh)
		for i in range(3):
			mirror_borders[i].position = mirror_rects[i].position - Vector2(4, 4)
			mirror_borders[i].size = mirror_rects[i].size + Vector2(8, 8)
			mirror_borders[i].color = Color(1.0, 0.75, 0.15) if i == mirror_selected else Color(0.08, 0.09, 0.11)

func _make_mirror(layer: CanvasLayer, rect: Rect2, local_offset: Vector3, local_dir: Vector3, fov: float,
		quad_pos: Vector3, quad_size: Vector2, quad_yaw_deg: float, vp_size: Vector2i) -> void:
	var viewport := SubViewport.new()
	viewport.size = vp_size  # render above HUD display size so the image stays sharp
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.own_world_3d = false
	add_child(viewport)
	var cam := Camera3D.new()
	cam.fov = fov
	cam.cull_mask = 0xFFFFF & ~2  # exclude physical mirror quads (layer 2)
	cam.near = 0.05
	cam.far = 300.0
	viewport.add_child(cam)
	var border := ColorRect.new()
	border.color = Color(0.08, 0.09, 0.11)
	layer.add_child(border)
	mirror_borders.append(border)
	var tex := TextureRect.new()
	tex.texture = viewport.get_texture()
	tex.position = rect.position
	tex.size = rect.size
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	layer.add_child(tex)
	mirror_rects.append(tex)
	mirror_cameras.append(cam)
	mirror_defs.append({"offset": local_offset, "dir": local_dir, "quad_yaw": quad_yaw_deg})
	# Physical mirror on the car body: same rendered view on a quad at the real
	# mirror location, facing the driver. UV is flipped horizontally because a
	# mirror reverses left/right (a plain backward camera would show the car's
	# left on the right side of the image, like turning your head, not a mirror).
	var quad := MeshInstance3D.new()
	var qmesh := QuadMesh.new()
	qmesh.size = quad_size
	var qmat := StandardMaterial3D.new()
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.albedo_texture = viewport.get_texture()
	qmat.uv1_scale = Vector3(-1.0, 1.0, 1.0)
	qmat.uv1_offset = Vector3(1.0, 0.0, 0.0)
	qmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	qmesh.material = qmat
	quad.mesh = qmesh
	quad.layers = 2  # only the driver camera sees the mirror surface itself
	quad.position = quad_pos
	quad.rotation.y = deg_to_rad(quad_yaw_deg)
	car_node.add_child(quad)
	physical_mirrors.append(quad)

func _build_mirrors() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	var d: Dictionary = car_data["dimensions_m"]
	var half_w: float = float(d["width_m"]) * 0.5
	# Rear-view mirror (top centre) and door mirrors (left/right edges).
	# _layout_hud() re-anchors them to the actual window size.
	# These are real rendered views from cameras at the mirror positions.
	# Interior mirror on the windshield header; door mirrors door-mounted (MXP10),
	# angled toward the driver. Note: at standard h65 the physical mirrors sit
	# mostly outside the frame (as in a real car on a small screen), so the HUD
	# mirrors remain as a toggleable aid (M: physical / physical+HUD / off).
	# Camera FOV = the real mirror's field of view, NOT a wide camera squeezed
	# into a small rect (that made objects ~5-7x too small angularly).
	# Interior flat mirror: field ~ angle subtended at the eye, ~21 deg wide;
	# camera hFOV ~33 deg (vFOV 10 at 3.27 aspect; a little wider than the
	# flat-mirror field so the rear window + road behind both fit).
	# Door mirrors are convex: field wider than their angular size,
	# ~40 deg hFOV estimated (vFOV 26 at 1.59 aspect), magnification
	# ~0.38 like a real convex door mirror.
	# Default aim: interior centred on the rear window; door mirrors show the
	# lane beside + rear quarter with a strip of car body at the inner edge,
	# like a correctly adjusted real mirror. 1/2/3 + Shift+arrows adjust.
	_make_mirror(layer, Rect2(460, 8, 360, 110), local_pos(0, 1.50, 1.95), Vector3(0, -0.09, 1), 10.0,
		local_pos(0, 1.48, 2.04), Vector2(0.24, 0.07), 0.0, Vector2i(1024, 300))
	_make_mirror(layer, Rect2(12, 374, 270, 170), local_pos(-0.90, 1.14, 2.22), Vector3(-0.18, -0.06, 1), 26.0,
		local_pos(-0.90, 1.14, 2.10), Vector2(0.17, 0.11), 38.0, Vector2i(768, 484))
	_make_mirror(layer, Rect2(998, 374, 270, 170), local_pos(0.90, 1.14, 2.22), Vector3(0.18, -0.06, 1), 26.0,
		local_pos(0.90, 1.14, 2.10), Vector2(0.17, 0.11), -38.0, Vector2i(768, 484))

func _update_mirrors() -> void:
	for i in range(mirror_cameras.size()):
		mirror_rects[i].visible = mirror_mode == 1 and not overhead_view
		mirror_borders[i].visible = mirror_rects[i].visible
		if i < physical_mirrors.size():
			physical_mirrors[i].visible = mirror_mode != 2
		if mirror_mode == 2:
			continue
		var def: Dictionary = mirror_defs[i]
		var pos: Vector3 = car_node.global_transform * (def["offset"] as Vector3)
		# Adjustment rotates the reflected view direction (yaw about Y, pitch
		# about the car's lateral axis); the physical quad tilts by half the
		# angle, as a real mirror does (reflection doubles the tilt).
		var adj := Basis(Vector3.UP, deg_to_rad(mirror_yaw_deg[i])) \
			* Basis(Vector3.RIGHT, deg_to_rad(mirror_pitch_deg[i]))
		var dir: Vector3 = (car_node.global_transform.basis * adj * (def["dir"] as Vector3)).normalized()
		mirror_cameras[i].global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), pos)
		if i < physical_mirrors.size():
			physical_mirrors[i].rotation = Vector3(
				deg_to_rad(mirror_pitch_deg[i] * 0.5),
				deg_to_rad(float(def["quad_yaw"]) + mirror_yaw_deg[i] * 0.5), 0.0)

# ---------------------------------------------------------------- input / frame update

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_idle_s = 0.0
		# Mouse = head-look. Neck + torso twist, not a free camera: both
		# sides reach ~165 deg so the driver can look back over either
		# shoulder (reversing, merging, blind-spot check). Quick-look [ ]
		# stays ~70 deg for intersection glances.
		head_yaw = clampf(head_yaw - event.relative.x * 0.0022, deg_to_rad(-165.0), deg_to_rad(165.0))
		head_pitch = clampf(head_pitch - event.relative.y * 0.0022, deg_to_rad(-38.0), deg_to_rad(28.0))
	if event is InputEventKey and event.pressed and event.shift_pressed \
			and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		# Mirror angle adjustment for the selected mirror (echo allowed so
		# holding the key sweeps the angle). Shift+arrows never drive.
		var step: float = 1.0
		match event.keycode:
			KEY_LEFT:
				mirror_yaw_deg[mirror_selected] = clampf(mirror_yaw_deg[mirror_selected] + step, -15.0, 15.0)
			KEY_RIGHT:
				mirror_yaw_deg[mirror_selected] = clampf(mirror_yaw_deg[mirror_selected] - step, -15.0, 15.0)
			KEY_UP:
				mirror_pitch_deg[mirror_selected] = clampf(mirror_pitch_deg[mirror_selected] + step, -10.0, 10.0)
			KEY_DOWN:
				mirror_pitch_deg[mirror_selected] = clampf(mirror_pitch_deg[mirror_selected] - step, -10.0, 10.0)
		_save_display_cfg()
		model.last_shift_message = "%s 角度 左右%+.0f° 上下%+.0f°" % [
			MIRROR_NAMES[mirror_selected], mirror_yaw_deg[mirror_selected], mirror_pitch_deg[mirror_selected]]
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if menu_open:
			if event.keycode == KEY_0:
				menu_open = false
				lesson_active = false
				_reset_to_start()
			elif event.keycode >= KEY_1 and event.keycode <= KEY_8:
				_start_lesson(event.keycode - KEY_0)
			_update_lesson_ui()
			return
		if event.keycode == KEY_TAB:
			menu_open = true
			_update_lesson_ui()
			return
		if event.keycode == KEY_ENTER and lesson_active and lesson_engine.finished:
			_start_lesson(int(lesson_engine.lesson["id"]))
			return
		match event.keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_F:
				model.request_shift(1)
			KEY_R:
				model.request_shift(-1)
			KEY_Q:
				indicator = 0 if indicator == 1 else 1
				hazard = false
			KEY_E:
				indicator = 0 if indicator == -1 else -1
				hazard = false
			KEY_X:
				hazard = not hazard
			KEY_F1:
				assist_corners = not assist_corners
			KEY_F2:
				assist_path = not assist_path
			KEY_F4:
				assist_peripheral = not assist_peripheral
				model.last_shift_message = "周辺動態補助: %s（訓練補助）" % ("ON" if assist_peripheral else "off")
			KEY_F3:
				overhead_view = not overhead_view
				overhead_camera.current = overhead_view
				driver_camera.current = not overhead_view
			KEY_M:
				mirror_mode = (mirror_mode + 1) % 3
				mirrors_on = mirror_mode != 2
				model.last_shift_message = "ミラー: %s" % ["車体のみ", "車体+HUD補助", "オフ"][mirror_mode]
			KEY_1, KEY_2, KEY_3:
				# 1=left door, 2=interior, 3=right door (spatial order).
				mirror_selected = [1, 0, 2][event.keycode - KEY_1]
				if mirror_mode == 2:
					mirror_mode = 1
					mirrors_on = true
				_layout_hud()
				model.last_shift_message = "%s 選択中（Shift+矢印で角度、0でリセット）" % MIRROR_NAMES[mirror_selected]
			KEY_0:
				mirror_yaw_deg[mirror_selected] = 0.0
				mirror_pitch_deg[mirror_selected] = 0.0
				_save_display_cfg()
				model.last_shift_message = "%s 角度リセット" % MIRROR_NAMES[mirror_selected]
			KEY_B:
				mirror_hud_size_mode = (mirror_hud_size_mode + 1) % 3
				_save_display_cfg()
				_layout_hud()
				model.last_shift_message = "HUDミラーの大きさ: %s" % MIRROR_HUD_SIZE_NAMES[mirror_hud_size_mode]
			KEY_L:
				auto_return_on = not auto_return_on
				model.last_shift_message = "視線の自動復帰: %s" % ("ON" if auto_return_on else "OFF")
			KEY_T:
				_reset_to_start()
				head_yaw = 0.0
				head_pitch = deg_to_rad(-11.0)
			KEY_V:
				_apply_surface(surface_index + 1)
			KEY_O:
				time_of_day = (time_of_day + 1) % 3
				_apply_time_weather()
				model.last_shift_message = "時間帯: %s（天候: %s）" % [TIME_NAMES[time_of_day], WEATHER_NAMES[weather]]
			KEY_P:
				weather = (weather + 1) % 3
				_apply_time_weather()
				model.last_shift_message = "天候: %s（時間帯: %s）%s" % [WEATHER_NAMES[weather], TIME_NAMES[time_of_day], " 路面湿・水深%.1fmm" % model.water_depth_mm if weather == 2 else ""]
			KEY_SEMICOLON:
				light_mode = (light_mode + 1) % 3
				_apply_lights()
				model.last_shift_message = "ライト: %s" % LIGHT_NAMES[light_mode]
			KEY_APOSTROPHE:
				wiper_mode = (wiper_mode + 1) % 4
				wiper_rest_s = 0.0
				model.last_shift_message = "ワイパー（左レバー）: %s" % WIPER_NAMES[wiper_mode]
			KEY_Y:
				var presets: Array[int] = [0, 4, 8, 12, 16]
				var idx: int = presets.find(traffic_density)
				traffic_density = presets[(idx + 1) % presets.size()] if idx >= 0 else 8
				traffic.set_density(traffic_density)
				model.last_shift_message = "交通量: 車%d台（歩行者・自転車・列車あり）" % traffic_density
			KEY_H:
				show_help = not show_help
				_layout_hud()
			KEY_C:
				show_calib = not show_calib
				_layout_hud()
			KEY_G:
				fov_mode = (fov_mode + 1) % 3
				_apply_fov()
				_save_display_cfg()
				model.last_shift_message = "視野モード: %s（垂直%.1f°）" % [FOV_MODE_NAMES[fov_mode], driver_camera.fov]
			KEY_N:
				vignette_on = not vignette_on
			KEY_I:
				seat_fore_m = clampf(seat_fore_m + 0.01, -0.10, 0.10)
				_save_display_cfg()
				model.last_shift_message = "シート 前後 %+.0fcm 高さ %+.0fcm" % [seat_fore_m * 100.0, seat_height_m * 100.0]
			KEY_K:
				seat_fore_m = clampf(seat_fore_m - 0.01, -0.10, 0.10)
				_save_display_cfg()
				model.last_shift_message = "シート 前後 %+.0fcm 高さ %+.0fcm" % [seat_fore_m * 100.0, seat_height_m * 100.0]
			KEY_U:
				seat_height_m = clampf(seat_height_m + 0.01, -0.06, 0.06)
				_save_display_cfg()
				model.last_shift_message = "シート 前後 %+.0fcm 高さ %+.0fcm" % [seat_fore_m * 100.0, seat_height_m * 100.0]
			KEY_J:
				seat_height_m = clampf(seat_height_m - 0.01, -0.06, 0.06)
				_save_display_cfg()
				model.last_shift_message = "シート 前後 %+.0fcm 高さ %+.0fcm" % [seat_fore_m * 100.0, seat_height_m * 100.0]
			KEY_EQUAL, KEY_KP_ADD:
				viewing_distance_m = clampf(viewing_distance_m - 0.02, 0.25, 2.0)
				_apply_fov()
			KEY_MINUS, KEY_KP_SUBTRACT:
				viewing_distance_m = clampf(viewing_distance_m + 0.02, 0.25, 2.0)
				_apply_fov()
			KEY_PERIOD:
				display_height_m = clampf(display_height_m + 0.005, 0.08, 0.8)
				_apply_fov()
			KEY_COMMA:
				display_height_m = clampf(display_height_m - 0.005, 0.08, 0.8)
				_apply_fov()

func quick_look_angle(side: int, held_s: float) -> float:
	# Stage 1 (tap): 45 deg. Stage 2 (held > 0.35 s): 90 deg. Instant, no sweep.
	return float(side) * deg_to_rad(90.0 if held_s > 0.35 else 45.0)

func _auto_return_step(delta: float) -> void:
	if mouse_idle_s < 3.0:
		return
	head_yaw = move_toward(head_yaw, 0.0, delta * deg_to_rad(14.0))
	head_pitch = move_toward(head_pitch, deg_to_rad(-11.0), delta * deg_to_rad(9.0))

func _process(delta: float) -> void:
	if menu_open and not drive_test:
		_update_hud()
		frame_count += 1
		if screenshot_path != "" and frame_count == 14:
			var img: Image = get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(screenshot_path)
			print("screenshot saved: ", screenshot_path)
			get_tree().quit(0)
		return
	var shift_held: bool = Input.is_key_pressed(KEY_SHIFT)
	var throttle: float = 1.0 if (Input.is_key_pressed(KEY_W) or (Input.is_key_pressed(KEY_UP) and not shift_held)) else 0.0
	# Plain S/Down = normal progressive press; Shift+S = panic stomp, which
	# the model treats as a fast pedal application that triggers brake
	# assist (BAS). A binary key cannot express pedal speed, so the two
	# regimes a real foot produces are two inputs (docs/physics.md).
	var brake: float = 0.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		brake = 2.0 if shift_held else 1.0
	var steer: float = 0.0
	if Input.is_key_pressed(KEY_A) or (Input.is_key_pressed(KEY_LEFT) and not shift_held):
		steer += 1.0
	if Input.is_key_pressed(KEY_D) or (Input.is_key_pressed(KEY_RIGHT) and not shift_held):
		steer -= 1.0
	model.parking_brake = Input.is_key_pressed(KEY_SPACE)
	if drive_test:
		# Fixed 60 Hz simulation, 16 substeps per rendered frame so llvmpipe's
		# low frame rate does not stretch wall-clock time. Inputs come from the
		# scripted driver below, through the same model.step() a player uses.
		for i in range(16):
			var inp: Dictionary = _drive_inputs(1.0 / 60.0)
			model.parking_brake = bool(inp.get("parking", false))
			_step_model(1.0 / 60.0, inp["throttle"], inp["brake"], inp["steer"])
		course_map.update_map(16.0 / 60.0)
		traffic.update_traffic(16.0 / 60.0, Vector2(model.position.x, model.position.z), model.heading, model.speed, indicator)
	else:
		_step_model(delta, throttle, brake, steer)
		course_map.update_map(delta)
		traffic.update_traffic(delta, Vector2(model.position.x, model.position.z), model.heading, model.speed, indicator)
	_check_traffic_contact()
	if lesson_test:
		_lesson_test_step(delta)
	elif lesson_active:
		_update_lesson(delta)
	contact_cooldown = maxf(contact_cooldown - delta, 0.0)
	if hold_demo_steering:
		model.steering_angle = deg_to_rad(20.0)
	blink_time += delta
	# Quick look: INSTANT jump (smooth rotation made the user dizzy). Tap [ / ]
	# for a 45 deg glance, keep holding past 0.35 s for 90 deg, release snaps
	# back. Two stages: intersection check vs blind-spot check.
	var quick_side: int = 0
	if Input.is_key_pressed(KEY_BRACKETLEFT) or quick_look_qa == 1:
		quick_side = 1
	elif Input.is_key_pressed(KEY_BRACKETRIGHT) or quick_look_qa == -1:
		quick_side = -1
	if quick_side != 0:
		quick_held_s += delta
		quick_yaw = quick_look_angle(quick_side, quick_held_s)
	else:
		quick_held_s = 0.0
		quick_yaw = 0.0
	# Auto-return: after 3 s without mouse movement, gaze drifts gently back
	# to forward. Not while reversing (look-back must stay), not during
	# quick-look, any mouse movement interrupts instantly. L toggles.
	mouse_idle_s += delta
	if auto_return_on and not drive_test and quick_side == 0 and model.gear() != "R":
		_auto_return_step(delta)
	_update_car_transform()
	_update_camera()
	_update_mirrors()
	_update_assists()
	_update_lamps()
	_update_wipers(delta)
	_update_hud()
	frame_count += 1
	if frame_count == 3:
		_layout_hud()
	if pending_drive_shot != "":
		var img: Image = get_viewport().get_texture().get_image()
		var path: String = "res://screenshots/drive/" + pending_drive_shot + ".png"
		if img != null:  # headless dummy renderer returns null
			img.save_png(ProjectSettings.globalize_path(path))
		print("DRIVE screenshot saved: ", path, " gear=", model.gear(),
			" speed_kmh=", snappedf(model.speed * 3.6, 0.1))
		pending_drive_shot = ""
	if screenshot_path != "" and frame_count == 14:
		var img: Image = get_viewport().get_texture().get_image()
		if img != null:
			img.save_png(screenshot_path)
		print("screenshot saved: ", screenshot_path)
		print("camera pos ", driver_camera.global_position, " wheel pos ", steering_wheel_node.global_position)
		get_tree().quit(0)

func _step_model(dt: float, throttle: float, brake: float, steer: float) -> void:
	model.slope_grade = course_map.grade_along(model.position, model.heading)
	model.step(dt, throttle, brake, steer)
	_resolve_collision()

func _check_traffic_contact() -> void:
	var who: String = traffic.player_contact(Vector2(model.position.x, model.position.z))
	if who != "" and contact_cooldown <= 0.0:
		contact_count += 1
		if lesson_active:
			lesson_engine.deduct("contact", who + "に接触")
		contact_message = "接触！（%s）%d回目" % [who, contact_count]
		contact_cooldown = 1.0
		model.speed = 0.0
		print("CONTACT traffic ", who, " at ", model.position, " count=", contact_count)

func _resolve_collision() -> void:
	var d: Dictionary = car_data["dimensions_m"]
	var front_m: float = float(d["wheelbase_m"]) + float(d["front_overhang_m"])
	var hit: Dictionary = course_map.collide(model.position, model.heading,
		float(d["width_m"]) * 0.5, front_m, float(d["rear_overhang_m"]))
	if hit["hit"]:
		var push: Vector2 = hit["push"]
		model.position += Vector3(push.x, 0.0, push.y)
		if float(hit["penetration"]) < 0.02:
			return  # grazing scrape (<2 cm): push out only, no contact count
		# Contact: kill most speed (training feedback, no damage model).
		if absf(model.speed) > 0.4:
			model.speed *= 0.25
		else:
			model.speed = 0.0
		if contact_cooldown <= 0.0:
			contact_count += 1
			if lesson_active:
				lesson_engine.deduct("contact", String(hit["name"]) + "に接触")
			contact_message = "接触！（%s）%d回目" % [hit["name"], contact_count]
			contact_cooldown = 1.0
			print("CONTACT ", hit["name"], " obstacle=", hit["centre"], " at ", model.position, " heading=", rad_to_deg(model.heading), " pen=", hit["penetration"], " push=", hit["push"], " count=", contact_count)

func _update_car_transform() -> void:
	var ground_y: float = course_map.elevation_at(Vector2(model.position.x, model.position.z))
	model.position.y = ground_y
	car_node.position = model.position
	# Body pitch follows the slope (smoothed over grade breaks).
	var target_pitch: float = atan(model.slope_grade)
	car_pitch = lerpf(car_pitch, target_pitch, 0.12)
	car_node.rotation = Vector3(car_pitch, model.heading, 0.0)
	var ack: Array = model.ackermann_angles()  # [left, right]
	for i in range(front_wheel_pivots.size()):
		front_wheel_pivots[i].rotation.y = ack[i]
	var tire_r: float = float(car_data["dimensions_m"]["tire_radius_m"])
	for spinner in wheel_spinners:
		spinner.rotation.x -= model.speed / tire_r * get_process_delta_time()
	# Steering wheel visual: rotate about its own axis (child torus is in XY plane).
	steering_wheel_node.rotation.z = deg_to_rad(model.steering_wheel_angle_deg())

func _update_camera() -> void:
	var eye: Dictionary = car_data["eye_point_m"]
	var eye_local := local_pos(float(eye["eye_lateral_m"]),
		float(eye["eye_height_m"]) + seat_height_m,
		float(eye["eye_forward_from_rear_axle_m"]) + seat_fore_m)
	# Neck pivot slightly behind/below the eye: turning the head moves the eye a little,
	# which is how you lean to see around the A-pillar in a real car.
	var neck_local: Vector3 = eye_local + Vector3(0, -0.08, 0.12)
	var eff_yaw: float = clampf(head_yaw + quick_yaw, deg_to_rad(-165.0), deg_to_rad(165.0))
	var head_basis := Basis(Vector3.UP, eff_yaw) * Basis(Vector3.RIGHT, head_pitch)
	var eye_offset: Vector3 = head_basis * (eye_local - neck_local)
	# Torso twist when looking far either side (reversing / blind spot):
	# shoulders rotate, so the head moves toward the cabin centre and
	# slightly forward, clearing the driver's own seat back/headrest.
	var twist: float = clampf((absf(eff_yaw) - deg_to_rad(80.0)) / deg_to_rad(70.0), 0.0, 1.0)
	eye_offset += Vector3(-0.35 * twist, 0.02 * twist, -0.15 * twist)
	var eye_world: Vector3 = car_node.global_transform * (neck_local + eye_offset)
	var look_dir: Vector3 = (car_node.global_transform.basis * head_basis * Vector3(0, 0, -1)).normalized()
	var up: Vector3 = (car_node.global_transform.basis * head_basis * Vector3.UP).normalized()
	driver_camera.global_transform = Transform3D(Basis.looking_at(look_dir, up), eye_world)
	if overhead_view and iso_view:
		var cam_pos: Vector3 = car_node.global_transform * Vector3(5.6, 3.2, -6.4)
		var target: Vector3 = car_node.global_transform * Vector3(0, 0.6, -1.45)
		overhead_camera.global_transform = Transform3D(
			Basis.looking_at((target - cam_pos).normalized(), Vector3.UP), cam_pos)
	elif overhead_view:
		var centre: Vector3 = car_node.global_transform * local_pos(0, 0, 1.45)
		overhead_camera.global_transform = Transform3D(
			Basis.looking_at(Vector3.DOWN, Vector3(0, 0, -1)), centre + Vector3(0, overhead_height, 0))

func _update_lamps() -> void:
	var blink_on: bool = fmod(blink_time, 0.9) < 0.5
	for key in indicator_lamps.keys():
		var active: bool = hazard or (indicator == 1 and key == "left") or (indicator == -1 and key == "right")
		var color := Color(1.0, 0.6, 0.05) if (active and blink_on) else Color(0.45, 0.25, 0.05)
		for lamp in indicator_lamps[key]:
			(lamp as MeshInstance3D).material_override = unshaded(color)
	var brake_color := Color(1.0, 0.1, 0.1) if model.brake_pedal > 0.05 else (Color(0.75, 0.08, 0.08) if light_mode > 0 else Color(0.4, 0.05, 0.05))
	for lamp in brake_lamps:
		lamp.material_override = unshaded(brake_color)

func _update_peripheral_cues() -> void:
	# Training aid only: glow at the screen edge on the side of a
	# moving actor in the peripheral bearing band (50-140 deg from
	# forward, within 28 m). Strength by closeness. Never on by
	# default; recorded as assist use like the other aids.
	if not peripheral_left:
		return
	var left_a: float = 0.0
	var right_a: float = 0.0
	if assist_peripheral and traffic:
		var p_pos := Vector2(model.position.x, model.position.z)
		var actors: Array = []
		for i in range(mini(traffic.density, traffic.cars.size())):
			actors.append([traffic.cars[i]["pos"], float(traffic.cars[i]["speed"])])
		for ped in traffic.peds:
			actors.append([ped["pos"], float(ped["speed"])])
		for cyc in traffic.cyclists:
			actors.append([cyc["pos"], float(cyc["speed"])])
		for a in actors:
			if float(a[1]) < 0.4:
				continue
			var v: Vector2 = a[0] - p_pos
			var dist: float = v.length()
			if dist < 2.0 or dist > 28.0:
				continue
			var bearing: float = atan2(-v.x, -v.y)
			var rel: float = absf(rad_to_deg(wrapf(bearing - model.heading, -PI, PI)))
			if rel < 50.0 or rel > 140.0:
				continue
			var strength: float = clampf(1.0 - dist / 28.0, 0.15, 0.85)
			if wrapf(bearing - model.heading, -PI, PI) > 0.0:
				left_a = maxf(left_a, strength)
			else:
				right_a = maxf(right_a, strength)
	peripheral_left.color = Color(1.0, 0.75, 0.2, left_a * 0.55)
	peripheral_right.color = Color(1.0, 0.75, 0.2, right_a * 0.55)

func _update_hud() -> void:
	var kmh: float = model.speed * 3.6
	if vignette_rect:
		vignette_rect.visible = vignette_on
		if vignette_on:
			# Attention cue only: grows from 40 km/h, capped subtle.
			var strength: float = clampf((absf(kmh) - 40.0) / 80.0, 0.0, 1.0) * 0.38
			(vignette_rect.material as ShaderMaterial).set_shader_parameter("strength", strength)
	if abs_label:
		if model.abs_active:
			abs_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.1))
			abs_label.text = "ABS 作動中"
		else:
			abs_label.add_theme_color_override("font_color", Color(0.4, 0.42, 0.45))
			abs_label.text = "ABS"
	_update_peripheral_cues()
	speed_label.text = "%.0f km/h" % absf(kmh)
	# Cluster: speed needle sweeps 120 deg (0 km/h, lower-left) to -120 deg
	# (180 km/h, lower-right); tach needle follows throttle/creep roughly.
	if cluster_speed_needle:
		cluster_speed_needle.rotation.z = deg_to_rad(120.0 - clampf(absf(kmh), 0.0, 180.0) / 180.0 * 240.0)
	if cluster_tach_needle:
		var rpm_frac: float = clampf(0.12 + model.throttle_pedal * 0.55 + absf(kmh) / 220.0, 0.0, 1.0)
		cluster_tach_needle.rotation.z = deg_to_rad(120.0 - rpm_frac * 240.0)
	if cluster_speed_label:
		cluster_speed_label.text = "%.0f" % absf(kmh)
	# Surface state, prominent: wet must be unmistakable (braking differs a lot).
	var surf: Dictionary = surfaces[surface_index]
	var surf_name: String = surf["name"]
	if weather == 2 and surface_index == 0:
		surf_name = "アスファルト・湿（雨）"
	surface_label.text = "%s・%s　" % [TIME_NAMES[time_of_day], WEATHER_NAMES[weather]]
	if model.surface_mu < 0.6:
		surface_label.text += "路面: %s μ=%.2f（制動距離↑）" % [surf_name, model.surface_mu]
		surface_label.add_theme_color_override("font_color", Color(0.45, 0.8, 1.0))
	else:
		surface_label.text += "路面: %s μ=%.2f" % [surf_name, model.surface_mu]
		surface_label.add_theme_color_override("font_color", Color(0.75, 0.78, 0.82))
	for g in gear_labels.keys():
		var gl: Label = gear_labels[g]
		if g == model.gear():
			gl.add_theme_color_override("font_color", Color(1.0, 0.75, 0.15))
		else:
			gl.add_theme_color_override("font_color", Color(0.55, 0.58, 0.62))
	var assists: String = "四隅:%s 予測進路:%s 俯瞰:%s 周辺動態:%s" % [
		"ON" if assist_corners else "off",
		"ON" if assist_path else "off",
		"ON" if overhead_view else "off",
		"ON" if assist_peripheral else "off"]
	var offroad: float = course_map.offroad_distance(Vector2(model.position.x, model.position.z))
	hud_label.text = "ハンドル %.0f° 舵角 %.1f°
アクセル %.0f%% ブレーキ %.0f%%
視野 %s 垂直%.1f° 水平%.1f°［G］
補助 %s
場所 %s 接触 %d回%s" % [
		model.steering_wheel_angle_deg(), rad_to_deg(model.steering_angle),
		model.throttle_pedal * 100.0, model.brake_pressure * 100.0,
		FOV_MODE_NAMES[fov_mode], driver_camera.fov, horizontal_fov(driver_camera.fov),
		assists, course_map.location_name(Vector2(model.position.x, model.position.z)),
		contact_count, "（コース外！）" if offroad > 1.0 else ""]
	message_label.text = contact_message if contact_cooldown > 0.0 else model.last_shift_message
	if show_calib:
		var size: Vector2 = get_viewport().get_visible_rect().size
		var aspect: float = size.x / maxf(size.y, 1.0)
		var hfov: float = rad_to_deg(2.0 * atan(tan(deg_to_rad(driver_camera.fov) * 0.5) * aspect))
		calib_label.text = "視角校正（Cで閉じる）現在: %s%s
視角校正（Cで閉じる）
画面（窓）の高さ %.1f cm　［ , / . で調整 ］
目から画面まで %.0f cm　［ - / + で調整 ］
垂直FOV %.1f°　水平FOV %.1f°
実測に合わせると、画面が目に張る角度と一致します。
周辺視野は再現できないので、首振りとミラーで確認してください。" % [
			FOV_MODE_NAMES[fov_mode],
			"" if fov_mode == 1 else "（校正値はGで校正にすると反映）",
			display_height_m * 100.0, viewing_distance_m * 100.0, driver_camera.fov, hfov]
		_layout_hud()


# ---------------------------------------------------------------- M5 lessons
func _build_lesson_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	lesson_panel = _panel(layer)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.08, 0.88)
	style.set_corner_radius_all(10)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	lesson_panel.add_theme_stylebox_override("panel", style)
	lesson_label = Label.new()
	lesson_label.add_theme_font_size_override("font_size", 24)
	lesson_panel.add_child(lesson_label)

func _menu_text() -> String:
	var lines: Array[String] = ["friendly-driving メニュー", "0：フリー走行"]
	for def in LessonsScript.definitions():
		lines.append("%d：課題「%s」" % [int(def["id"]), String(def["name"])])
	lines.append("Tab：いつでもメニューに戻る")
	return "\n".join(lines)

func _update_lesson_ui() -> void:
	if lesson_panel == null:
		return
	lesson_panel.visible = menu_open or lesson_active
	if menu_open:
		lesson_label.text = _menu_text()
	elif lesson_active:
		if lesson_engine.finished:
			lesson_label.text = lesson_engine.review_text()
		else:
			lesson_label.text = "課題%d「%s」 %d点\n%s\nTab：メニュー" % [
				int(lesson_engine.lesson["id"]), String(lesson_engine.lesson["name"]),
				lesson_engine.score(), String(lesson_engine.lesson["instruction"])]
	lesson_panel.reset_size()
	var size: Vector2 = get_viewport().get_visible_rect().size
	if size.x < 100.0:
		size = Vector2(1280, 720)
	lesson_panel.position = Vector2((size.x - lesson_panel.size.x) * 0.5,
		(size.y - lesson_panel.size.y) * 0.5) if (menu_open or lesson_engine.finished) \
		else Vector2((size.x - lesson_panel.size.x) * 0.5, size.y * 0.16)

func _start_lesson(id: int) -> void:
	var def: Dictionary = LessonsScript.definitions()[id - 1]
	lesson_engine.start(def)
	lesson_active = true
	menu_open = false
	lesson_flags.clear()
	drive_wp_index = 0
	lesson_test_stage = 0
	contact_count = 0
	indicator = 0
	hazard = false
	model.reset()
	var st: Vector2 = def["start"]
	model.position = Vector3(st.x, 0.0, st.y)
	model.heading = deg_to_rad(float(def["heading"]))
	head_yaw = 0.0
	head_pitch = deg_to_rad(-11.0)
	_update_car_transform()
	_update_lesson_ui()
	print("LESSON start ", id, " ", def["name"])

func _finish_lesson() -> void:
	if lesson_engine.finished:
		return
	# Final-position deductions, judged once at the goal.
	var def: Dictionary = lesson_engine.lesson
	var goal: Dictionary = def["goal"]
	var pos2 := Vector2(model.position.x, model.position.z)
	if goal["kind"] == "stop_near":
		var err: float = pos2.distance_to(goal["pos"])
		if err > 2.0:
			lesson_engine.deduct("stop_position", "停止目標から%.1fm" % err)
		if def.has("left_edge_x"):
			var gap: float = (model.position.x - 0.85) - float(def["left_edge_x"])
			if gap > 0.8:
				lesson_engine.deduct("stop_position", "左ラインから%.1fm離れている" % gap)
			elif gap < 0.05:
				lesson_engine.deduct("off_course", "左ラインに乗り上げ寸前（間隔%.2fm）" % gap)
	if goal["kind"] == "park":
		var perr: float = pos2.distance_to(goal["pos"])
		var herr: float = absf(rad_to_deg(wrapf(model.heading - deg_to_rad(float(goal["heading"])), -PI, PI)))
		if perr > 0.8 or herr > 12.0:
			lesson_engine.deduct("parking_position", "枠中心から%.1fm・角度ずれ%.0f°" % [perr, herr])
	lesson_engine.finished = true
	print("LESSON finish ", def["id"], " score=", lesson_engine.score(),
		" events=", lesson_engine.events.size())
	_update_lesson_ui()

func _update_lesson(delta: float) -> void:
	if lesson_engine.finished:
		return
	lesson_engine.elapsed_s += delta
	var def: Dictionary = lesson_engine.lesson
	var pos2 := Vector2(model.position.x, model.position.z)
	var kmh: float = absf(model.speed) * 3.6
	# Assist-use recording (any aid on at any point counts).
	if assist_corners: lesson_engine.note_assist("四隅マーカー")
	if assist_path: lesson_engine.note_assist("予測進路")
	if overhead_view: lesson_engine.note_assist("俯瞰")
	if assist_peripheral: lesson_engine.note_assist("周辺動態補助")
	if mirror_mode == 1: lesson_engine.note_assist("HUDミラー補助")
	# Head-check tracking: looking >30 deg either side counts as a check.
	if absf(head_yaw) > deg_to_rad(30.0) or quick_yaw != 0.0:
		lesson_flags["checked"] = true
		if head_yaw > deg_to_rad(30.0) or quick_yaw > 0.0:
			lesson_flags["checked_left"] = true
		if head_yaw < deg_to_rad(-30.0) or quick_yaw < 0.0:
			lesson_flags["checked_right"] = true
	# Start/reverse safety check: first movement without a prior check.
	if absf(model.speed) > 0.5 and not lesson_flags.has("moved"):
		lesson_flags["moved"] = true
		if (def.get("check_start", false) or def.get("check_reverse", false)) \
				and not lesson_flags.get("checked", false):
			lesson_engine.deduct("safety_check", "発進・後退前の確認なし", "start_check")
	# Speed limit (sustained 1 s, once per 10 s window).
	if kmh > float(def["speed_limit_kmh"]) + 3.0:
		lesson_flags["speed_t"] = float(lesson_flags.get("speed_t", 0.0)) + delta
		if float(lesson_flags["speed_t"]) > 1.0:
			lesson_engine.deduct("speed", "%.0fkm/h（目安%.0f）" % [kmh, float(def["speed_limit_kmh"])],
				"speed_" + str(int(lesson_engine.elapsed_s / 10.0)))
			lesson_flags["speed_t"] = 0.0
	else:
		lesson_flags["speed_t"] = 0.0
	# Off-course (derail small): >0.6 m outside roads/bays for 1 s.
	if course_map.offroad_distance(pos2) > 0.6:
		lesson_flags["off_t"] = float(lesson_flags.get("off_t", 0.0)) + delta
		if float(lesson_flags["off_t"]) > 1.0:
			lesson_engine.deduct("off_course", "コース外を走行",
				"off_" + str(int(lesson_engine.elapsed_s / 10.0)))
			lesson_flags["off_t"] = 0.0
	else:
		lesson_flags["off_t"] = 0.0
	# Turn lessons: indicator + check + signal, judged at the stop line.
	if def.has("turn") and not lesson_flags.has("turn_judged") \
			and model.position.z < float(def["signal_z"]) + 12.0:
		# Indicator should already be on 30 m before; judge at 12 m out.
		if indicator != int(def["turn"]):
			lesson_engine.deduct("indicator", "右左折の合図なし／遅い", "turn_indicator")
		lesson_flags["turn_judged"] = true
	if def.has("signal_z") and not lesson_flags.has("signal_judged") \
			and model.position.z < float(def["signal_z"]):
		lesson_flags["signal_judged"] = true
		if course_map.signal_state("NS", course_map.map_time, 0.0) == "red":
			lesson_engine.deduct("signal", "赤信号で停止線を越えた", "signal")
		var need_left: bool = int(def.get("turn", 0)) == 1
		if need_left and not lesson_flags.get("checked_left", false):
			lesson_engine.deduct("safety_check", "左折前の左後方（巻き込み）確認なし", "turn_check")
		if not need_left and def.has("turn") and not lesson_flags.get("checked_right", false):
			lesson_engine.deduct("safety_check", "右折前の右後方確認なし", "turn_check")
	if def.get("crosswalk", false) and not lesson_flags.has("crosswalk_judged") \
			and model.position.x > -72.0:
		lesson_flags["crosswalk_judged"] = true
		if kmh > 15.0:
			lesson_engine.deduct("crosswalk", "横断歩道を%.0fkm/hで通過" % kmh, "crosswalk")
	# Goal.
	var goal: Dictionary = def["goal"]
	var dist: float = pos2.distance_to(goal["pos"])
	match String(goal["kind"]):
		"reach":
			if dist < float(goal["radius"]):
				_finish_lesson()
		"stop_near", "park":
			if dist < float(goal["radius"]) and absf(model.speed) < 0.05 \
					and lesson_flags.has("moved"):
				lesson_flags["stop_t"] = float(lesson_flags.get("stop_t", 0.0)) + delta
				if float(lesson_flags["stop_t"]) > 1.0:
					_finish_lesson()
			else:
				lesson_flags["stop_t"] = 0.0
	_update_lesson_ui()

# Scripted lesson completion (--lesson-test): drives each lesson with the
# same digital inputs via the waypoint follower (reverse lessons use a
# reverse follower), asserting every lesson finishes and scores.
func _lesson_test_waypoints(id: int) -> Array:
	match id:
		1: return [{"p": Vector2(-81.75, 12), "v": 12.0, "stop": 1.2, "stop_r": 1.2}]
		2: return [{"p": Vector2(-30.3, -8), "v": 6.0}, {"p": Vector2(-30, -15), "v": 5.0, "tight": true}, {"p": Vector2(-30, -20), "v": 5.0, "tight": true},
			{"p": Vector2(-30, -30), "v": 6.0}]
		3: return [{"p": Vector2(9.2, 11), "v": 8.0, "stop": 1.2, "stop_r": 1.2}]
		6: return [{"p": Vector2(9, 10), "v": 10.0}, {"p": Vector2(9, -20), "v": 10.0},
			{"p": Vector2(9, -42), "v": 8.0}]
		7: return [{"p": Vector2(-81.75, 12), "v": 12.0}, {"p": Vector2(-82.2, 5), "v": 6.0},
			{"p": Vector2(-84, 1.5), "v": 4.5}, {"p": Vector2(-87, -0.8), "v": 4.5}, {"p": Vector2(-92, -1.75), "v": 6.0},
			{"p": Vector2(-102, -1.75), "v": 9.0}]
		8: return [{"p": Vector2(-81.75, 12), "v": 12.0}, {"p": Vector2(-81, 4), "v": 6.0},
			{"p": Vector2(-80, 0.5), "v": 4.5}, {"p": Vector2(-77, 0.2), "v": 4.5}, {"p": Vector2(-72, 1.5), "v": 5.0},
			{"p": Vector2(-58, 1.75), "v": 9.0}]
	return []

func _lesson_test_step(delta: float) -> void:
	# Called once per rendered frame; run fixed 60 Hz substeps like drive-test.
	for i in range(16):
		_lesson_test_substep(1.0 / 60.0)
		if not lesson_test:
			break

func _lesson_test_substep(dt: float) -> void:
	lesson_test_time += dt
	_update_lesson(dt)
	var id: int = int(lesson_engine.lesson["id"])
	# Scripted driver does the checks/indicator a good student would.
	if lesson_test_time < 0.5:
		head_yaw = deg_to_rad(60.0) if id != 8 else deg_to_rad(-60.0)
	elif lesson_test_time < 1.0:
		head_yaw = deg_to_rad(-60.0) if id != 7 else deg_to_rad(60.0)
	else:
		head_yaw = 0.0
	if id == 7: indicator = 1
	if id == 8: indicator = -1
	if id in [7, 8]:
		course_map.map_time = 5.0  # NS green
	var inp: Dictionary = {"throttle": 0.0, "brake": 1.0, "steer": 0.0}
	if id in [4, 5]:
		inp = _lesson_reverse_inputs(dt, id)
	else:
		if model.gear() != "D":
			inp["brake"] = 1.0
			if lesson_test_time > 1.0:
				model.brake_pedal = 1.0
				model.request_shift(1)
		else:
			inp = _follow_waypoints(_lesson_test_waypoints(id), dt)
	model.parking_brake = false
	_step_model(dt, float(inp["throttle"]), float(inp["brake"]), float(inp["steer"]))
	course_map.update_map(dt)
	if lesson_engine.finished or lesson_test_time > 120.0:
		lesson_test_results.append({"id": id, "finished": lesson_engine.finished,
			"score": lesson_engine.score(), "events": lesson_engine.events.size(),
			"assists": lesson_engine.assists_used.duplicate()})
		print("LESSON-TEST ", id, " finished=", lesson_engine.finished,
			" score=", lesson_engine.score(), " t=", snappedf(lesson_test_time, 0.1))
		if id >= 8 or lesson_test_single:
			var all_ok: bool = lesson_test_single or lesson_test_results.size() == 8
			for r in lesson_test_results:
				all_ok = all_ok and bool(r["finished"])
			print("LESSON-TEST ", "PASS" if all_ok else "FAIL", " ", lesson_test_results)
			lesson_test = false
			get_tree().quit(0 if all_ok else 1)
		else:
			drive_wp_index = 0
			lesson_test_stage = 0
			lesson_test_time = 0.0
			_start_lesson(id + 1)

func _lesson_reverse_inputs(dt: float, id: int) -> Dictionary:
	# Stage 0: drive forward past the bay. Stage 1+: reverse through
	# intermediate rear-axle targets into the bay.
	var forward_wp: Array = [{"p": Vector2(90, 27), "v": 6.0, "stop": 0.8, "stop_r": 1.0}] if id == 4 \
		else [{"p": Vector2(-65, 36.8), "v": 6.0, "stop": 0.8, "stop_r": 1.0}]
	if lesson_test_stage == 0:
		if model.gear() != "D":
			if lesson_test_time > 1.0:
				model.brake_pedal = 1.0
				model.request_shift(1)
			return {"throttle": 0.0, "brake": 1.0, "steer": 0.0}
		var r: Dictionary = _follow_waypoints(forward_wp, dt)
		if r["done"]:
			lesson_test_stage = 1
			drive_wp_index = 0
			return {"throttle": 0.0, "brake": 1.0, "steer": 0.0}
		return r
	if model.gear() != "R":
		model.brake_pedal = 1.0
		model.request_shift(-1)
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0}
	# Open-loop reverse manoeuvre by heading thresholds (full-lock arc,
	# then straighten), like a taught parking procedure.
	var h_deg: float = rad_to_deg(model.heading)
	var delta_des: float = 0.0
	var done_rev: bool = false
	if id == 4:
		if lesson_test_stage == 1:
			delta_des = -0.67
			if h_deg > 252.0:
				lesson_test_stage = 2
		else:
			delta_des = 0.0
			done_rev = model.position.x <= 85.4
	else:
		if lesson_test_stage == 1:
			delta_des = 0.67
			if h_deg < 35.0:
				lesson_test_stage = 2
		elif lesson_test_stage == 2:
			delta_des = -0.67
			if h_deg > 88.0:
				lesson_test_stage = 3
		else:
			delta_des = 0.0
			done_rev = model.position.x >= -59.0
	var goal_pos: Vector2 = lesson_engine.lesson["goal"]["pos"]
	if done_rev or Vector2(model.position.x, model.position.z).distance_to(goal_pos) < 1.1:
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0}
	var steer: float = clampf((delta_des - model.steering_angle) * 4.0 - model.steering_velocity * 0.25, -1.0, 1.0)
	var throttle: float = 0.6 if model.speed > -0.7 else 0.0
	return {"throttle": throttle, "brake": 0.0, "steer": steer}

# ---------------------------------------------------------------- scripted drive-through

func _drive_shot(name: String) -> void:
	if drive_shots.has(name):
		return
	drive_shots[name] = true
	# Capture on the next rendered frame via the existing screenshot path logic:
	# queue it; _process saves when frame_count hits the target below.
	pending_drive_shot = name

var pending_drive_shot: String = ""

# Route waypoints: {p, v (km/h), stop (s), shot}. Left-lane centres (Japan).
var drive_route: Array = [
	{"p": Vector2(-81.75, 30), "v": 20.0, "shot": "01-crossing-signal"},
	{"p": Vector2(-81.75, -55), "v": 25.0},
	{"p": Vector2(-86, -66), "v": 12.0},
	{"p": Vector2(-104, -68), "v": 18.0},
	{"p": Vector2(-104, -72), "v": 8.0, "shot": "02-crank-entry"},
	{"p": Vector2(-105.1, -68), "v": 6.0},
	{"p": Vector2(-107.5, -65), "v": 6.0},
	{"p": Vector2(-111, -63.5), "v": 6.0},
	{"p": Vector2(-111.5, -60), "v": 6.0},
	{"p": Vector2(-111.8, -56), "v": 5.0},
	{"p": Vector2(-112.5, -53.4), "v": 3.5},
	{"p": Vector2(-111.5, -51), "v": 3.5, "lock": 1.0},
	{"p": Vector2(-109, -50), "v": 3.5, "lock": 1.0},
	{"p": Vector2(-105, -49.6), "v": 6.0, "shot": "03-crank"},
	{"p": Vector2(-103.4, -50), "v": 5.0},
	{"p": Vector2(-101, -49), "v": 3.0, "lock": -1.0},
	{"p": Vector2(-100, -46.6), "v": 3.0, "lock": -1.0},
	{"p": Vector2(-100.6, -42), "v": 7.0},
	{"p": Vector2(-100.6, -12), "v": 12.0},
	{"p": Vector2(-98.5, -5), "v": 9.0},
	{"p": Vector2(-94, -1.6), "v": 9.0},
	{"p": Vector2(-85, -1.6), "v": 12.0},
	{"p": Vector2(-72, -1.6), "v": 12.0},
	{"p": Vector2(-60, -1.75), "v": 25.0},
	{"p": Vector2(0, -1.75), "v": 25.0},
	{"p": Vector2(4, -1.75), "v": 9.0},
	{"p": Vector2(7.5, -4), "v": 8.0},
	{"p": Vector2(9, -9), "v": 8.0, "shot": "04-narrow-road"},
	{"p": Vector2(9, -20), "v": 10.0},
	{"p": Vector2(9, -40), "v": 10.0},
	{"p": Vector2(9, -45.5), "v": 6.0, "stop": 2.0, "shot": "05-stop-sign"},
	{"p": Vector2(14, -51.5), "v": 10.0},
	{"p": Vector2(58, -51.5), "v": 22.0},
	{"p": Vector2(68, -48), "v": 10.0},
	{"p": Vector2(71.5, -16), "v": 20.0, "shot": "06-signal2"},
	{"p": Vector2(72.5, -6), "v": 10.0},
	{"p": Vector2(75, -2.5), "v": 9.0},
	{"p": Vector2(80, -1.75), "v": 10.0},
	# New town district: east road north, shopping street east (parked cars),
	# vertical street south, residential street west, back to parking.
	# Corners are arc-sampled (r=6 m, 4.5 km/h): single apex waypoints
	# made the follower swing wide and graze corner buildings (T-000005).
	# Desired-angle clamp is full lock (0.67 rad), not 0.5 rad.
	{"p": Vector2(100, -1.6), "v": 18},
	{"p": Vector2(105.5, -1.6), "v": 4.5},
	{"p": Vector2(107.8, -2.06), "v": 4.5},
	{"p": Vector2(109.74, -3.36), "v": 4.5},
	{"p": Vector2(111.04, -5.3), "v": 4.5},
	{"p": Vector2(111.5, -7.6), "v": 4.5},
	{"p": Vector2(111.5, -12), "v": 9},
	{"p": Vector2(111.5, -13.3), "v": 4.5},
	{"p": Vector2(111.96, -15.6), "v": 4.5},
	{"p": Vector2(113.26, -17.54), "v": 4.5},
	{"p": Vector2(115.2, -18.84), "v": 4.5},
	{"p": Vector2(117.5, -19.3), "v": 4.5},
	{"p": Vector2(126, -19.3), "v": 11, "shot": "07-shopping-street"},
	{"p": Vector2(129.5, -19.3), "v": 4.5},
	{"p": Vector2(131.8, -18.84), "v": 4.5},
	{"p": Vector2(133.74, -17.54), "v": 4.5},
	{"p": Vector2(135.04, -15.6), "v": 4.5},
	{"p": Vector2(135.5, -13.3), "v": 4.5},
	{"p": Vector2(135.5, -2), "v": 11, "shot": "08-residential"},
	{"p": Vector2(135.5, 5), "v": 9},
	{"p": Vector2(135.5, 9.4), "v": 4.5},
	{"p": Vector2(135.04, 11.7), "v": 4.5},
	{"p": Vector2(133.74, 13.64), "v": 4.5},
	{"p": Vector2(131.8, 14.3), "v": 4.5},
	{"p": Vector2(129.5, 14.6), "v": 4.5},
	{"p": Vector2(120, 14.6), "v": 11},
	{"p": Vector2(116.5, 14.6), "v": 4.5},
	{"p": Vector2(114.2, 14.3), "v": 4.5},
	{"p": Vector2(112.26, 13.64), "v": 4.5},
	{"p": Vector2(110.96, 11.7), "v": 4.5},
	{"p": Vector2(110.5, 9.4), "v": 4.5},
	{"p": Vector2(110.5, 8), "v": 7},
	{"p": Vector2(110.5, 7.6), "v": 4.5},
	{"p": Vector2(110.04, 5.3), "v": 4.5},
	{"p": Vector2(108.74, 3.36), "v": 4.5},
	{"p": Vector2(106.8, 2.06), "v": 4.5},
	{"p": Vector2(104.5, 1.6), "v": 4.5},
	{"p": Vector2(98, 1.6), "v": 11},
	{"p": Vector2(94, 1.2), "v": 8},
	{"p": Vector2(91.8, 2.5), "v": 6},
	{"p": Vector2(90.8, 6), "v": 6},
	{"p": Vector2(91.5, 12), "v": 7, "shot": "09-parking-entry"},
	{"p": Vector2(92, 17), "v": 6},
	{"p": Vector2(93.5, 19.5), "v": 5},
	{"p": Vector2(94.4, 20.25), "v": 4.0, "stop": 1.5, "stop_r": 0.7, "shot": "10-parked"},
]
var drive_wp_index: int = 0
var drive_stop_timer: float = 0.0
var drive_flags: Dictionary = {}
var drive_slope_stage: int = 0
var drive_slope_x0: float = 0.0

func _follow_waypoints(waypoints: Array, dt: float) -> Dictionary:
	# Digital-input waypoint follower: same throttle/brake/steer a player gives.
	if drive_wp_index >= waypoints.size():
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "done": true}
	var wp: Dictionary = waypoints[drive_wp_index]
	var target: Vector2 = wp["p"]
	var pos2 := Vector2(model.position.x, model.position.z)
	var to_wp: Vector2 = target - pos2
	var dist: float = to_wp.length()
	if wp.has("shot"):
		_drive_shot(wp["shot"])
	var stop_s: float = float(wp.get("stop", 0.0))
	if stop_s > 0.0 and dist < float(wp.get("stop_r", 1.6)):
		# Arrived at a stop point: hold brake, count, then move on.
		if absf(model.speed) < 0.05:
			drive_stop_timer += dt
			if drive_stop_timer >= stop_s:
				drive_flags["stopped_" + str(drive_wp_index)] = true
				drive_wp_index += 1
				drive_stop_timer = 0.0
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "done": false}
	var fwd2 := Vector2(-sin(model.heading), -cos(model.heading))
	var passed: bool = to_wp.dot(fwd2) < 0.0 and dist < 7.0
	var advance_r: float = 0.9 if wp.has("tight") else maxf(1.8, absf(model.speed) * 0.55)
	if (dist < advance_r or (passed and not wp.has("tight"))) and stop_s <= 0.0:
		drive_wp_index += 1
		return _follow_waypoints(waypoints, dt)
	var desired: float = atan2(-to_wp.x, -to_wp.y)
	var err: float = wrapf(desired - model.heading, -PI, PI)
	var target_speed: float = float(wp["v"]) / 3.6
	# Pure-pursuit desired road-wheel angle, then torque feedback to reach it.
	# (Open-loop torque from heading error overshoots badly at parking speed,
	# where aligning stiffness is low and the wheel spins to lock.)
	var delta_des: float = clampf(atan2(2.0 * model.wheelbase * sin(err), clampf(dist, 1.8, 7.0)),
		-0.67, 0.67)
	var steer: float = clampf((delta_des - model.steering_angle) * 4.0
		- model.steering_velocity * 0.25, -1.0, 1.0)
	if wp.has("lock"):
		# Crank bends need full lock held, like a real driver, but only
		# once close to the bend point (early lock swings the nose out).
		steer = float(wp["lock"])
	if absf(err) > 0.45:
		target_speed = minf(target_speed, 2.2)
	if stop_s > 0.0:
		target_speed = minf(target_speed, maxf(dist * 0.45, 0.55))
	var throttle: float = 0.0
	var brake: float = 0.0
	if model.speed < target_speed - 0.18:
		throttle = 1.0
	elif model.speed > target_speed + 0.45:
		brake = 1.0
	return {"throttle": throttle, "brake": brake, "steer": steer, "done": false}

func _drive_setup_pose(pos: Vector3, heading_deg: float) -> void:
	# Test setup only: place the car, then drive with real inputs from there.
	model.reset()
	model.position = pos
	model.heading = deg_to_rad(heading_deg)
	head_yaw = 0.0
	drive_shifts_done = 0
	drive_phase_time = 0.0

func _drive_shift_to_d(brake_held: bool) -> bool:
	# Returns true once in D (shifts P->R->N->D with brake, like a player).
	if model.gear() == "D":
		return true
	if brake_held and drive_phase_time > 0.3 + float(drive_shifts_done) * 0.25:
		model.request_shift(1)
		drive_shifts_done += 1
	return false

func _drive_inputs(dt: float) -> Dictionary:
	if drive_finished:
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0}
	drive_time += dt
	drive_phase_time += dt
	drive_max_speed_kmh = maxf(drive_max_speed_kmh, model.speed * 3.6)
	drive_telemetry_acc += dt
	if drive_telemetry_acc >= 2.0:
		drive_telemetry_acc = 0.0
		print("DRIVE t=%.0fs phase=%d gear=%s speed=%.1fkm/h pos=(%.1f,%.1f) heading=%.0fdeg steer=%.0fdeg loc=%s contacts=%d" % [
			drive_time, drive_phase, model.gear(), model.speed * 3.6,
			model.position.x, model.position.z, rad_to_deg(model.heading), rad_to_deg(model.steering_angle),
			course_map.location_name(Vector2(model.position.x, model.position.z)), contact_count])
	var out: Dictionary = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "parking": false}
	match drive_phase:
		0:  # Shift to D at the start pose.
			out["brake"] = 1.0
			if _drive_shift_to_d(true) and drive_phase_time > 1.2:
				drive_wp_index = 0
				_next_drive_phase()
		1:  # Main route: crossing/signal1, crank, town, narrow, stop, signal2, parking.
			var r: Dictionary = _follow_waypoints(drive_route, dt)
			out.merge(r, true)
			if r["done"]:
				drive_flags["route_done"] = true
				drive_flags["parked_pos"] = model.position
				_drive_setup_pose(Vector3(-127, 0, 44), -90.0)  # S-curve entry, heading east
				drive_wp_index = 0
				_next_drive_phase()
			if drive_phase_time > 360.0:
				print("DRIVE route timeout at waypoint ", drive_wp_index)
				_finish_drive_test()
		2:  # S-curve through to the arterial.
			if model.gear() != "D":
				out["brake"] = 1.0
				_drive_shift_to_d(true)
			else:
				var s_wps: Array = []
				var s_pts: Array = course_map._s_curve_points()
				for i in range(s_pts.size() - 1):
					for k in range(3):
						var sp: Vector2 = (s_pts[i] as Vector2).lerp(s_pts[i + 1], float(k) / 3.0)
						# Offset toward the arc centre: rear axle on the centreline
						# swings the nose into the outer kerb.
						var centre: Vector2 = Vector2(-112, 36.5) if sp.x < -104.5 else Vector2(-97, 36.5)
						if sp.distance_to(centre) > 5.0 and sp.distance_to(centre) < 9.0:
							sp += (centre - sp).normalized() * 0.35
						s_wps.append({"p": sp, "v": 4.0})
				s_wps[s_wps.size() - 1] = {"p": Vector2(-82, 29), "v": 7.0,
					"stop": 1.0, "shot": "09-s-curve-exit"}
				s_wps[10]["shot"] = "09-s-curve"
				var r2: Dictionary = _follow_waypoints(s_wps, dt)
				out.merge(r2, true)
				if r2["done"]:
					drive_flags["s_done"] = true
					# Slope: on the steep 11% segment heading west (uphill).
					_drive_setup_pose(Vector3(-88, 0, 70), 90.0)
					drive_slope_stage = 0
					_next_drive_phase()
			if drive_phase_time > 90.0:
				print("DRIVE S-curve timeout")
				_finish_drive_test()
		3:  # Slope: hold, N rollback, D creep rollback, parking hold, hill climb.
			out.merge(_drive_slope(dt), true)
			if drive_flags.get("slope_done", false):
				_drive_setup_pose(Vector3(-126, 0, -68), -90.0)  # north loop, heading east
				model.surface_mu = float(car_data["dynamics"]["mu_dry_asphalt"])
				brake_stage = 0
				_next_drive_phase()
			if drive_phase_time > 90.0:
				print("DRIVE slope timeout stage ", drive_slope_stage)
				_finish_drive_test()
		4, 5:  # Full-brake stop from 40 km/h: phase 4 dry, phase 5 wet.
			if brake_stage == 0:
				out["brake"] = 1.0
				if _drive_shift_to_d(true) and drive_phase_time > 1.2:
					brake_stage = 1
			elif brake_stage == 1:
				out["throttle"] = 1.0
				if model.speed * 3.6 >= 40.0:
					brake_start_z = model.position.x
					brake_stage = 2
					print("BRAKE-TEST %s: braking from %.1f km/h at x=%.1f" % [
						"dry" if drive_phase == 4 else "wet", model.speed * 3.6, brake_start_z])
			else:
				out["brake"] = 1.0
				if absf(model.speed) < 0.03 and drive_phase_time > 2.0:
					var dist: float = model.position.x - brake_start_z
					if drive_phase == 4:
						dry_brake_dist = dist
						print("BRAKE-TEST dry stopping distance from 40 km/h: %.2f m" % dist)
						_drive_setup_pose(Vector3(-126, 0, -68), -90.0)
						model.surface_mu = float(car_data["dynamics"]["mu_wet_asphalt"])
						brake_stage = 0
						_next_drive_phase()
					else:
						wet_brake_dist = dist
						print("BRAKE-TEST wet stopping distance from 40 km/h: %.2f m" % dist)
						_finish_drive_test()
			if drive_phase_time > 60.0:
				print("BRAKE-TEST timeout phase ", drive_phase)
				_finish_drive_test()
	return out

func _drive_slope(dt: float) -> Dictionary:
	var out: Dictionary = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "parking": false}
	match drive_slope_stage:
		0:  # Shift to D, brake held on the steep slope.
			out["brake"] = 1.0
			if _drive_shift_to_d(true) and drive_phase_time > 1.2:
				_drive_shot("10-slope")
				drive_slope_x0 = model.position.x
				drive_slope_stage = 1
				drive_phase_time = 0.0
		1:  # Brake hold check (1.5 s): must not move.
			out["brake"] = 1.0
			if drive_phase_time > 1.5:
				drive_flags["slope_brake_hold"] = absf(model.position.x - drive_slope_x0) < 0.05
				model.request_shift(-1)  # D -> N (brake held)
				drive_slope_stage = 2
				drive_phase_time = 0.0
				drive_slope_x0 = model.position.x
		2:  # N, no brake: must roll back east (downhill) within 2.5 s.
			if drive_phase_time > 2.5:
				drive_flags["slope_n_rollback_m"] = model.position.x - drive_slope_x0
				drive_slope_stage = 3
				drive_phase_time = 0.0
		3:  # Brake to stop, shift N -> D.
			out["brake"] = 1.0
			if absf(model.speed) < 0.05 and drive_phase_time > 0.4:
				model.request_shift(1)
				drive_slope_x0 = model.position.x
				drive_slope_stage = 4
				drive_phase_time = 0.0
		4:  # D creep only on 11%: creep torque < slope gravity, rolls back slowly.
			if drive_phase_time > 2.5:
				drive_flags["slope_creep_rollback_m"] = model.position.x - drive_slope_x0
				drive_slope_stage = 5
				drive_phase_time = 0.0
		5:  # Parking brake hold: foot brake released, must not move.
			out["brake"] = 1.0
			out["parking"] = true
			if drive_phase_time > 0.6:
				out["brake"] = 0.0
				if drive_phase_time < 0.7:
					drive_slope_x0 = model.position.x
			if drive_phase_time > 2.6:
				drive_flags["slope_parking_hold"] = absf(model.position.x - drive_slope_x0) < 0.08
				drive_slope_stage = 6
				drive_phase_time = 0.0
		6:  # Hill start: throttle, climb west to the summit flat.
			out["throttle"] = 1.0
			if model.position.x < -99.0:
				drive_flags["slope_climbed"] = true
				_drive_shot("11-slope-summit")
				drive_flags["slope_done"] = true
			if drive_phase_time > 25.0:
				drive_flags["slope_climbed"] = false
				drive_flags["slope_done"] = true
	return out

func _next_drive_phase() -> void:
	print("DRIVE phase %d -> %d at t=%.1fs gear=%s pos=(%.1f,%.1f) speed=%.1fkm/h" % [
		drive_phase, drive_phase + 1, drive_time, model.gear(),
		model.position.x, model.position.z, model.speed * 3.6])
	drive_phase += 1
	drive_phase_time = 0.0
	drive_shifts_done = 0

var drive_finished: bool = false

func _finish_drive_test() -> void:
	if drive_finished:
		return
	drive_finished = true
	var finite: bool = is_finite(model.position.x) and is_finite(model.position.z) \
		and is_finite(model.speed) and is_finite(model.heading)
	var parked: Vector3 = drive_flags.get("parked_pos", Vector3(999, 0, 999))
	var ok: bool = finite \
		and drive_flags.get("route_done", false) \
		and drive_flags.get("s_done", false) \
		and absf(parked.x - 94.4) < 1.2 and absf(parked.z - 20.25) < 1.2 \
		and drive_flags.get("slope_brake_hold", false) \
		and float(drive_flags.get("slope_n_rollback_m", 0.0)) > 0.8 \
		and float(drive_flags.get("slope_creep_rollback_m", 99.0)) > 0.05 \
		and float(drive_flags.get("slope_creep_rollback_m", 99.0)) < float(drive_flags.get("slope_n_rollback_m", 0.0)) \
		and drive_flags.get("slope_parking_hold", false) \
		and drive_flags.get("slope_climbed", false) \
		and contact_count == 0 \
		and dry_brake_dist > 5.0 and dry_brake_dist < 16.0 \
		and wet_brake_dist > dry_brake_dist * 1.35
	print("DRIVE-TEST flags=", drive_flags)
	print("DRIVE-TEST max_speed=%.1fkm/h contacts=%d dry_brake=%.2fm wet_brake=%.2fm finite=%s" % [
		drive_max_speed_kmh, contact_count, dry_brake_dist, wet_brake_dist, str(finite)])
	print("DRIVE-TEST ", "PASS" if ok else "FAIL")
	drive_test = false
	get_tree().quit(0 if ok else 1)

# ---------------------------------------------------------------- self test (headless)

func _run_self_test() -> bool:
	var ok: bool = true
	var m: RefCounted = VehicleModelScript.new(car_data)
	# Shift without brake must be refused.
	if m.request_shift(1):
		ok = false
		print("FAIL: shift without brake was accepted")
	m.brake_pedal = 1.0
	m.request_shift(1)  # P->R
	m.request_shift(1)  # R->N
	m.request_shift(1)  # N->D
	if m.gear() != "D":
		ok = false
		print("FAIL: expected D, got ", m.gear())
	# Creep: release brake, no throttle, car should roll forward slowly.
	for i in range(180):
		m.step(1.0 / 60.0, 0.0, 0.0, 0.0)
	print("creep speed after 3s: %.3f m/s, position %s" % [m.speed, str(m.position)])
	if m.speed < 0.5 or m.speed > 1.6:
		ok = false
		print("FAIL: creep speed out of expected range")
	# Full-lock turning radius (rear-axle centre) vs theory L / tan(delta).
	var d: Dictionary = car_data["dimensions_m"]
	var delta_max: float = deg_to_rad(float(car_data["steering"]["max_road_wheel_angle_deg"]))
	var radius: float = float(d["wheelbase_m"]) / tan(delta_max)
	print("min turning radius (rear axle centre): %.3f m" % radius)
	var m2: RefCounted = VehicleModelScript.new(car_data)
	m2.brake_pedal = 1.0
	m2.request_shift(1)
	m2.request_shift(1)
	m2.request_shift(1)
	m2.steering_angle = delta_max
	m2.speed = 1.0
	var steps: int = 0
	while m2.heading < PI * 0.5 and steps < 60 * 30:
		m2.speed = 1.0  # hold speed; steering held at full lock by direct set
		m2.steering_angle = delta_max
		m2.step(1.0 / 60.0, 0.0, 0.0, 1.0)
		steps += 1
	print("quarter turn: heading %.3f rad, pos %s, steps %d" % [m2.heading, str(m2.position), steps])
	# After a quarter turn left from facing -Z, rear axle should be near (-R, -R).
	if absf(m2.position.x + radius) > 0.35 or absf(m2.position.z + radius) > 0.35:
		ok = false
		print("FAIL: quarter-turn position does not match turning radius")
	var vfov: float = calibrated_vfov()
	print("calibrated vertical FOV: %.2f deg (display %.3f m, distance %.3f m)" % [vfov, display_height_m, viewing_distance_m])
	var saved_mode: int = fov_mode
	for mode in range(3):
		fov_mode = mode
		_apply_fov()
		var expect: float = vfov if mode == 1 else vfov_for_hfov(FOV_MODE_HFOV[mode])
		print("FOV mode %d %s: vertical %.1f deg horizontal %.1f deg" % [
			mode, FOV_MODE_NAMES[mode], driver_camera.fov, horizontal_fov(driver_camera.fov)])
		if absf(driver_camera.fov - expect) > 0.01:
			ok = false
			print("FAIL: FOV mode ", mode, " expected ", expect)
	fov_mode = saved_mode
	_apply_fov()
	# Quick-look two stages, instant.
	if absf(quick_look_angle(1, 0.1) - deg_to_rad(45.0)) > 0.001 \
			or absf(quick_look_angle(1, 0.5) - deg_to_rad(90.0)) > 0.001 \
			or absf(quick_look_angle(-1, 0.5) + deg_to_rad(90.0)) > 0.001:
		ok = false
		print("FAIL: quick-look stages")
	# Auto-return: no movement before 3 s idle, drifts to forward after.
	head_yaw = deg_to_rad(60.0)
	head_pitch = deg_to_rad(10.0)
	mouse_idle_s = 1.0
	_auto_return_step(0.5)
	if absf(head_yaw - deg_to_rad(60.0)) > 0.001:
		ok = false
		print("FAIL: auto-return acted before timeout")
	mouse_idle_s = 5.0
	for i in range(600):
		_auto_return_step(1.0 / 60.0)
	if absf(head_yaw) > 0.001 or absf(head_pitch - deg_to_rad(-11.0)) > 0.001:
		ok = false
		print("FAIL: auto-return did not reach forward, yaw=", rad_to_deg(head_yaw))
	head_yaw = 0.0
	head_pitch = deg_to_rad(-11.0)
	# Braking from 40 km/h, full brake: wet must stop much longer than dry.
	var dists: Array[float] = []
	for mu_key in ["mu_dry_asphalt", "mu_wet_asphalt", "mu_concrete_dry", "mu_concrete_wet", "mu_dirt_dry", "mu_dirt_wet", "mu_gravel_dry", "mu_gravel_wet"]:
		var bm: RefCounted = VehicleModelScript.new(car_data)
		bm.brake_pedal = 1.0
		bm.request_shift(1)
		bm.request_shift(1)
		bm.request_shift(1)
		bm.surface_mu = float(car_data["dynamics"][mu_key])
		bm.speed = 40.0 / 3.6
		bm.brake_pedal = 1.0
		var guard: int = 0
		while absf(bm.speed) > 0.03 and guard < 60 * 20:
			bm.step(1.0 / 60.0, 0.0, 1.0, 0.0)
			guard += 1
		dists.append(-bm.position.z)
	var surf_names: Array[String] = ["asphalt-dry", "asphalt-wet", "concrete-dry", "concrete-wet", "dirt-dry", "dirt-wet", "gravel-dry", "gravel-wet"]
	for i in range(dists.size()):
		print("braking 40km/h %-13s %.2f m" % [surf_names[i], dists[i]])
	if dists[0] < 5.0 or dists[0] > 12.0 or dists[1] < dists[0] * 1.35:
		ok = false
		print("FAIL: dry/wet braking distances implausible")
	# Lower mu must not stop shorter (allow tiny numeric slack).
	var mus: Array[float] = [0.85, 0.45, 0.80, 0.60, 0.55, 0.35, 0.50, 0.35]
	for i in range(dists.size()):
		for j in range(dists.size()):
			if mus[i] < mus[j] - 0.01 and dists[i] < dists[j] - 0.05:
				ok = false
				print("FAIL: lower-mu surface stopped shorter")
	# Brake feel, two regimes: plain S = normal progressive press (decel
	# builds over ~0.6 s, not instant emergency), Shift+S = panic stomp +
	# BAS (near-full decel by ~0.25 s). Measured at 20/40/60 km/h.
	for kmh in [20.0, 40.0, 60.0]:
		for panic in [false, true]:
			var fm: RefCounted = VehicleModelScript.new(car_data)
			fm.brake_pedal = 1.0
			fm.request_shift(1)
			fm.request_shift(1)
			fm.request_shift(1)
			fm.brake_pedal = 0.0
			fm.speed = kmh / 3.6
			var ft: float = 0.0
			var decel_02: float = 0.0
			var t_full: float = -1.0
			while absf(fm.speed) > 0.03 and ft < 8.0:
				fm.step(1.0 / 60.0, 0.0, 2.0 if panic else 1.0, 0.0)
				ft += 1.0 / 60.0
				if absf(ft - 0.2) < 0.01:
					decel_02 = -fm.last_longitudinal_accel
				if t_full < 0.0 and fm.brake_pressure > 0.9:
					t_full = ft
			print("brake profile %.0fkm/h %s: stop %.2f s, dist %.2f m, decel@0.2s %.2f m/s2, t90%% %.2f s" % [kmh, "panic" if panic else "normal", ft, -fm.position.z, decel_02, t_full])
			if panic:
				if decel_02 < 3.0 or t_full < 0.0 or t_full > 0.45:
					ok = false
					print("FAIL: panic brake/BAS too slow at ", kmh)
			else:
				if decel_02 < 0.5 or decel_02 > 2.8 or t_full < 0.4 or t_full > 1.0:
					ok = false
					print("FAIL: normal brake onset wrong at ", kmh)
	# Wet surface must use wet mu speed factor (longer stop from 60 than dry).
	var wet60: RefCounted = VehicleModelScript.new(car_data)
	wet60.brake_pedal = 1.0
	wet60.request_shift(1); wet60.request_shift(1); wet60.request_shift(1)
	wet60.brake_pedal = 0.0
	wet60.surface_mu = float(car_data["dynamics"]["mu_wet_asphalt"])
	wet60.surface_wet = true
	wet60.speed = 60.0 / 3.6
	var wt: float = 0.0
	while absf(wet60.speed) > 0.03 and wt < 10.0:
		wet60.step(1.0 / 60.0, 0.0, 1.0, 0.0)
		wt += 1.0 / 60.0
	print("brake profile 60km/h wet normal: stop %.2f s, dist %.2f m" % [wt, -wet60.position.z])
	# ---- M2: map graph connectivity (every element reachable) ----
	var reachable: int = course_map.reachable_node_count()
	print("map graph: %d/%d nodes reachable" % [reachable, course_map.graph_nodes.size()])
	if reachable != course_map.graph_nodes.size():
		ok = false
		print("FAIL: road graph not fully connected")
	# Signal cycle: NS green -> yellow -> EW green, never both green.
	var sig_ok: bool = course_map.signal_state("NS", 1.0, 0.0) == "green" \
		and course_map.signal_state("NS", 13.0, 0.0) == "yellow" \
		and course_map.signal_state("EW", 20.0, 0.0) == "green" \
		and course_map.signal_state("NS", 20.0, 0.0) == "red"
	for t in range(64):
		if course_map.signal_state("NS", float(t) * 0.5, 0.0) == "green" \
				and course_map.signal_state("EW", float(t) * 0.5, 0.0) == "green":
			sig_ok = false
	print("signal cycle ok: ", sig_ok)
	if not sig_ok:
		ok = false
	# Slope elevation/grade: summit 1.54 m, gentle 7%, steep 11%.
	var h_top: float = course_map.elevation_at(Vector2(-100, 70))
	var g_gentle: float = course_map.gradient_at(Vector2(-113, 70)).x
	var g_steep: float = course_map.gradient_at(Vector2(-91, 70)).x
	print("slope: summit %.2f m, gentle %.1f%%, steep %.1f%%" % [h_top, g_gentle * 100.0, -g_steep * 100.0])
	if absf(h_top - 1.54) > 0.01 or absf(g_gentle - 0.07) > 0.002 or absf(g_steep + 0.11) > 0.002:
		ok = false
		print("FAIL: slope profile")
	# Slope physics: N rollback, parking hold, creep holds 7% not 11%.
	for grade in [0.11, 0.07]:
		var sm: RefCounted = VehicleModelScript.new(car_data)
		sm.brake_pedal = 1.0
		sm.request_shift(1)
		sm.request_shift(1)
		sm.request_shift(1)  # D
		sm.slope_grade = grade
		# D creep only, no throttle/brake, 3 s.
		for i in range(180):
			sm.step(1.0 / 60.0, 0.0, 0.0, 0.0)
		print("creep on %.0f%% grade: speed %.2f m/s pos_z %.2f" % [grade * 100.0, sm.speed, sm.position.z])
		if grade > 0.09 and sm.position.z < 0.05:
			ok = false
			print("FAIL: creep should roll back on 11%")
		if grade < 0.09 and sm.position.z > 0.05:
			ok = false
			print("FAIL: creep should hold/climb on 7%")
	var nm: RefCounted = VehicleModelScript.new(car_data)
	nm.brake_pedal = 1.0
	nm.request_shift(1)
	nm.request_shift(1)  # N
	nm.slope_grade = 0.11
	for i in range(180):
		nm.step(1.0 / 60.0, 0.0, 0.0, 0.0)
	print("N rollback on 11%%: speed %.2f m/s, rolled %.2f m" % [nm.speed, nm.position.z])
	if nm.position.z < 1.0:
		ok = false
		print("FAIL: N should roll back on slope")
	var pm: RefCounted = VehicleModelScript.new(car_data)
	pm.slope_grade = 0.11
	pm.parking_brake = true
	for i in range(180):
		pm.step(1.0 / 60.0, 0.0, 0.0, 0.0)
	if absf(pm.position.z) > 0.01 or absf(pm.speed) > 0.01:
		ok = false
		print("FAIL: parking brake should hold on 11%")
	# Collision: car overlapping a town building must be pushed out; free
	# space on the arterial must not collide.
	var hit_b: Dictionary = course_map.collide(Vector3(40, 0, -25), 0.0, 0.85, 3.56, 0.7)
	var hit_free: Dictionary = course_map.collide(Vector3(-81.75, 0, 30), 0.0, 0.85, 3.56, 0.7)
	var hit_kerb: Dictionary = course_map.collide(Vector3(-113.5, 0, -54), 0.0, 0.85, 3.56, 0.7)
	print("collision: building=%s free=%s crank-kerb=%s" % [hit_b["hit"], hit_free["hit"], hit_kerb["hit"]])
	if not hit_b["hit"] or hit_free["hit"] or not hit_kerb["hit"]:
		ok = false
		print("FAIL: collision detection")
	# Off-road: on arterial <= 0, in a building block > 5.
	var off_on: float = course_map.offroad_distance(Vector2(-80, 30))
	var off_off: float = course_map.offroad_distance(Vector2(40, -25))
	print("offroad distance: on-road %.2f, off-road %.2f" % [off_on, off_off])
	if off_on > 0.0 or off_off < 5.0:
		ok = false
		print("FAIL: offroad detection")
	# Mirrors: camera FOV must match the real mirror field (not a wide
	# camera squeezed into a small rect), adjustment must move the view,
	# and HUD size modes must order 実角 < 標準補助 < 大補助 for door mirrors.
	var mirror_hfovs: Array[float] = []
	for i in range(3):
		var asp: float = mirror_rects[i].size.x / mirror_rects[i].size.y
		mirror_hfovs.append(rad_to_deg(2.0 * atan(tan(deg_to_rad(mirror_cameras[i].fov) * 0.5) * asp)))
	print("mirror camera hFOV: interior %.1f left %.1f right %.1f" % mirror_hfovs)
	if mirror_hfovs[0] < 24.0 or mirror_hfovs[0] > 40.0 or mirror_hfovs[1] < 32.0 or mirror_hfovs[1] > 48.0:
		ok = false
		print("FAIL: mirror camera FOV not matched to real mirror field")
	var saved_yaw: float = mirror_yaw_deg[1]
	mirror_yaw_deg[1] = 10.0
	_update_mirrors()
	var dir_adj: Vector3 = -mirror_cameras[1].global_transform.basis.z
	mirror_yaw_deg[1] = saved_yaw
	_update_mirrors()
	var dir_base: Vector3 = -mirror_cameras[1].global_transform.basis.z
	var adj_angle: float = rad_to_deg(dir_base.angle_to(dir_adj))
	print("mirror adjustment 10deg yaw moves view by %.1f deg" % adj_angle)
	if adj_angle < 8.0 or adj_angle > 12.0:
		ok = false
		print("FAIL: mirror angle adjustment does not move the view")
	if not (MIRROR_HUD_SIZE_FACTORS[0][1] < MIRROR_HUD_SIZE_FACTORS[1][1]
			and MIRROR_HUD_SIZE_FACTORS[1][1] < MIRROR_HUD_SIZE_FACTORS[2][1]):
		ok = false
		print("FAIL: HUD mirror size mode ordering")
	# M3 traffic: signals obeyed, following gap kept, parked player
	# untouched, train passes during crossing warning.
	var tr: Dictionary = traffic.run_self_test()
	print("traffic: cars=%d peds=%d cyclists=%d min_gap=%.2fm red_runs=%d player_contacts=%d train_seen=%s yield_events=%d" % [
		tr["cars"], tr["peds"], tr["cyclists"], tr["min_gap_m"], tr["red_runs"], tr["player_contacts"], str(tr["train_seen"]), int(tr["yield_events"])])
	# Barrier sequence: raised before warning, down during train pass.
	var bf: Array[float] = [course_map.barrier_fraction_at(10.0), course_map.barrier_fraction_at(17.5),
		course_map.barrier_fraction_at(21.9), course_map.barrier_fraction_at(2.0)]
	print("barrier fraction t=10/17.5/21.9/2: %.2f %.2f %.2f %.2f" % bf)
	if bf[0] > 0.01 or bf[2] < 0.99 or bf[3] > 0.01:
		ok = false
		print("FAIL: barrier sequence")
	# ABS telltale source: wet panic brake activates ABS, dry normal does not.
	var am: RefCounted = VehicleModelScript.new(car_data)
	am.brake_pedal = 1.0
	am.request_shift(1); am.request_shift(1); am.request_shift(1)
	am.surface_mu = float(car_data["dynamics"]["mu_wet_asphalt"])
	am.speed = 40.0 / 3.6
	var abs_seen: bool = false
	for i in range(120):
		am.step(1.0 / 60.0, 0.0, 2.0, 0.0)
		abs_seen = abs_seen or am.abs_active
	var dm: RefCounted = VehicleModelScript.new(car_data)
	dm.brake_pedal = 1.0
	dm.request_shift(1); dm.request_shift(1); dm.request_shift(1)
	dm.speed = 40.0 / 3.6
	var dry_abs: bool = false
	for i in range(120):
		dm.step(1.0 / 60.0, 0.0, 1.0, 0.0)
		dry_abs = dry_abs or dm.abs_active
	print("ABS wet panic=%s dry normal=%s" % [str(abs_seen), str(dry_abs)])
	if not abs_seen or dry_abs:
		ok = false
		print("FAIL: ABS activation wet/dry")
	if float(tr["min_gap_m"]) < 0.5 or int(tr["red_runs"]) > 0 or int(tr["player_contacts"]) > 0 or not bool(tr["train_seen"]):
		ok = false
		print("FAIL: M3 traffic self-test")
	# M4: 9 time x weather combos apply; rain wets surface, raises water
	# depth (T-000014) and lengthens 40 km/h braking vs clear.
	var saved_t: int = time_of_day
	var saved_w: int = weather
	for t in range(3):
		for w in range(3):
			time_of_day = t
			weather = w
			_apply_time_weather()
			if rain_particles.emitting != (w == 2):
				ok = false
				print("FAIL: rain particles t=", t, " w=", w)
	weather = 2
	_apply_time_weather()
	print("rain: wet=%s mu=%.2f water_depth=%.1fmm" % [str(model.surface_wet), model.surface_mu, model.water_depth_mm])
	if not model.surface_wet or model.water_depth_mm <= 0.5:
		ok = false
		print("FAIL: rain must wet surface and raise water depth")
	var rain_dists: Array[float] = []
	for w in [0, 2]:
		weather = w
		_apply_time_weather()
		var rm: RefCounted = VehicleModelScript.new(car_data)
		rm.brake_pedal = 1.0
		rm.request_shift(1); rm.request_shift(1); rm.request_shift(1)
		rm.surface_mu = model.surface_mu
		rm.surface_wet = model.surface_wet
		rm.water_depth_mm = model.water_depth_mm
		rm.speed = 40.0 / 3.6
		var rg: int = 0
		while absf(rm.speed) > 0.03 and rg < 60 * 20:
			rm.step(1.0 / 60.0, 0.0, 1.0, 0.0)
			rg += 1
		rain_dists.append(-rm.position.z)
	print("braking 40km/h clear %.2f m rain %.2f m" % rain_dists)
	if rain_dists[1] < rain_dists[0] * 1.2:
		ok = false
		print("FAIL: rain braking must be longer than clear")
	# Lights + wipers cycle through all modes without error.
	for lm in range(3):
		light_mode = lm
		_apply_lights()
	for wm in range(4):
		wiper_mode = wm
		for i in range(120):
			_update_wipers(1.0 / 60.0)
	light_mode = 0
	wiper_mode = 0
	time_of_day = saved_t
	weather = saved_w
	_apply_time_weather()
	# M5: every deduction item fires once and lands in the review list;
	# assist use is recorded; retry resets score/events.
	var le: RefCounted = LessonsScript.new()
	le.start(LessonsScript.definitions()[0])
	for key in LessonsScript.DEDUCTIONS.keys():
		if not le.deduct(key, "self-test"):
			ok = false
			print("FAIL: deduction did not fire ", key)
	le.note_assist("四隅マーカー")
	var review: String = le.review_text()
	print("M5 deductions=", le.events.size(), " score=", le.score(), " assists=", le.assists_used)
	if le.events.size() != LessonsScript.DEDUCTIONS.size() or not review.contains("四隅マーカー") \
			or not review.contains("接触") or LessonsScript.definitions().size() != 8:
		ok = false
		print("FAIL: M5 deduction catalogue / review")
	le.start(LessonsScript.definitions()[0])
	if le.score() != 100 or not le.events.is_empty() or not le.assists_used.is_empty():
		ok = false
		print("FAIL: M5 retry reset")
	print("SELF-TEST ", "PASS" if ok else "FAIL")
	return ok
