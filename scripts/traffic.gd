extends Node3D
## M3 traffic: cars, pedestrians, cyclists, level-crossing train.
##
## Cars follow lane routes built from the course_map road graph nodes
## (left-hand traffic: lane centre offset to the left of the road
## centreline). Behaviour rules (docs/M3.md): obey signals and stop
## signs, follow the car ahead (IDM-lite), yield to the player and to
## pedestrians on crossings, indicate 30 m before a turn (道路交通法
## 施行令第21条: 30 m before the intersection), brake lamps on decel.
## Personalities are somewhat sloppy (speed factor, following gap,
## late/omitted indicators, stop-line offset, lane wobble, reaction
## delay) but never reckless: every car can always stop in time.
##
## Density is adjustable: --traffic=N (cars), Y key cycles presets.
## Drive-test defaults to 0 so the scripted route stays deterministic.

var course_map: Node3D
var density: int = 8
var rng := RandomNumberGenerator.new()
var cars: Array = []
var peds: Array = []
var cyclists: Array = []
var train_node: Node3D
var train_x: float = -999.0
var time_s: float = 0.0
var player_pos: Vector2 = Vector2(9999, 9999)
var player_heading: float = 0.0
var player_speed: float = 0.0
var player_indicator: int = 0  # -1 right, +1 left (for right-turn yielding)
var yield_events: int = 0  # right-turn yield episodes (self-test)
var headlights_on: bool = false  # M4: dusk/night/rain

func set_headlights(on: bool) -> void:
	headlights_on = on
var contact_events: int = 0
var enabled: bool = true  # drive-test (no --traffic) disables all actors

const CAR_COLOURS: Array = [
	Color(0.75, 0.76, 0.78), Color(0.16, 0.28, 0.45), Color(0.65, 0.2, 0.18),
	Color(0.2, 0.2, 0.22), Color(0.85, 0.85, 0.82), Color(0.3, 0.45, 0.35),
	Color(0.55, 0.45, 0.3), Color(0.45, 0.55, 0.7),
]
# Signal intersections: centre, offset, road half-width.
const SIGNALS: Array = [
	{"centre": Vector2(-80, 0), "offset": 0.0, "half": 3.5},
	{"centre": Vector2(70, 0), "offset": 8.0, "half": 3.0},
]
# Stop-sign stop lines: point on the driver's lane, approach heading.
const STOPS: Array = [
	{"p": Vector2(8.5, -44), "h": 0.0}, {"p": Vector2(11.5, 44), "h": PI},
	{"p": Vector2(8.5, -6.5), "h": 0.0}, {"p": Vector2(11.5, 6.5), "h": PI},
	{"p": Vector2(133.6, -11.5), "h": 0.0}, {"p": Vector2(136.4, -24.5), "h": PI},
	{"p": Vector2(133.6, 20.5), "h": 0.0}, {"p": Vector2(146.5, 17.5), "h": 0.0},
	{"p": Vector2(138.5, 31.0), "h": -PI / 2.0},
]

func mat(c: Color, r: float = 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = r
	return m

func unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m

func box(parent: Node, pos: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi

# ------------------------------------------------------------------ routes
## Build a closed lane route from graph node ids. Each segment is offset
## to the left (Japan) by lane_off; corners are rounded by Chaikin
## smoothing so cars turn on an arc instead of pivoting at the node.
func _route(node_ids: Array, lane_off: float) -> Array:
	var pts: Array = []
	var n: int = node_ids.size()
	for i in range(n):
		var a: Vector2 = course_map.graph_nodes[node_ids[i]]
		var b: Vector2 = course_map.graph_nodes[node_ids[(i + 1) % n]]
		var d: Vector2 = (b - a).normalized()
		var left := Vector2(-d.y, d.x)  # left of travel in xz (x east, z south)
		# Travel forward in xz is d; heading fwd=(-sin,-cos). Left side of
		# a northbound car (d=(0,-1)) is west (-1,0): (-d.y,d.x)=(1,0) is
		# east = right. So left = (d.y,-d.x).
		left = Vector2(d.y, -d.x)
		pts.append(a + left * lane_off)
		pts.append(b + left * lane_off)
	# Chaikin corner cutting, closed loop, 2 rounds.
	for _round in range(2):
		var out: Array = []
		var m: int = pts.size()
		for i in range(m):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % m]
			out.append(a.lerp(b, 0.25))
			out.append(a.lerp(b, 0.75))
		pts = out
	return pts

func _route_length(pts: Array) -> float:
	var total: float = 0.0
	for i in range(pts.size()):
		total += pts[i].distance_to(pts[(i + 1) % pts.size()])
	return total

## Position + heading at arc distance s along a closed route.
func _route_pose(pts: Array, s: float) -> Dictionary:
	var total: float = _route_length(pts)
	s = fmod(s, total)
	if s < 0.0:
		s += total
	var acc: float = 0.0
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var seg: float = a.distance_to(b)
		if acc + seg >= s:
			var t: float = (s - acc) / maxf(seg, 0.001)
			var pos: Vector2 = a.lerp(b, t)
			var d: Vector2 = (b - a).normalized()
			var heading: float = atan2(-d.x, -d.y)
			return {"pos": pos, "heading": heading, "seg": i}
		acc += seg
	return {"pos": pts[0], "heading": 0.0, "seg": 0}

## Turn angle (rad, + = left) of the route about dist_ahead metres on.
func _route_turn(pts: Array, s: float, dist_ahead: float) -> float:
	var h0: float = _route_pose(pts, s)["heading"]
	var h1: float = _route_pose(pts, s + dist_ahead)["heading"]
	return wrapf(h1 - h0, -PI, PI)

# ------------------------------------------------------------------ build
func build(map: Node3D, car_count: int) -> void:
	course_map = map
	density = car_count
	rng.seed = 20261226
	_build_cars()
	_build_peds()
	_build_cyclists()
	_build_train()

func set_density(n: int) -> void:
	density = clampi(n, 0, 24)
	for i in range(cars.size()):
		cars[i]["node"].visible = i < density

func _car_routes() -> Array:
	# Town loop, school loop, connector+town, new-town loop. Lane offset
	# ~1.5 m (6 m roads) / 2.0 m (8 m school loop) from centreline.
	return [
		{"pts": _route(["narrow_n", "town_n_mid", "town_ne", "town_se", "town_s_mid", "narrow_s"], 1.5), "limit": 30.0},
		{"pts": _route(["loop_nw", "loop_ne", "loop_se", "loop_sw"], 2.0), "limit": 30.0},
		{"pts": _route(["art_e", "narrow_mid", "signal2", "town_s_mid", "narrow_s", "narrow_mid"], 1.5), "limit": 40.0},
		{"pts": _route(["town_ne", "east_ne", "east_se", "town_se"], 1.5), "limit": 30.0},
		{"pts": _route(["shop_w", "shop_e", "res_e", "res_w"], 1.35), "limit": 30.0},
		{"pts": _route(["signal1", "art_e", "narrow_mid", "signal2", "town_n_mid", "narrow_n", "narrow_mid", "art_e"], 1.5), "limit": 40.0},
	]

func _build_cars() -> void:
	var routes: Array = _car_routes()
	var total_wanted: int = 24  # pool; density shows a subset
	for i in range(total_wanted):
		var route: Dictionary = routes[i % routes.size()]
		var pts: Array = route["pts"]
		var length: float = _route_length(pts)
		var node := Node3D.new()
		add_child(node)
		var colour: Color = CAR_COLOURS[i % CAR_COLOURS.size()]
		# Body: lower + cabin + glass, real compact-car size ~4.0x1.7x1.5.
		box(node, Vector3(0, 0.55, 0), Vector3(1.7, 0.62, 4.0), mat(colour, 0.35))
		box(node, Vector3(0, 1.12, 0.15), Vector3(1.55, 0.55, 2.1), mat(Color(0.12, 0.16, 0.22), 0.25))
		box(node, Vector3(0, 1.42, 0.15), Vector3(1.5, 0.07, 2.0), mat(colour, 0.35))
		for wx in [-0.78, 0.78]:
			for wz in [-1.35, 1.35]:
				var wheel := MeshInstance3D.new()
				var wm := CylinderMesh.new()
				wm.top_radius = 0.31
				wm.bottom_radius = 0.31
				wm.height = 0.2
				wm.radial_segments = 14
				wm.material = mat(Color(0.08, 0.08, 0.09), 0.9)
				wheel.mesh = wm
				wheel.position = Vector3(wx, 0.31, wz)
				wheel.rotation.z = PI / 2.0
				node.add_child(wheel)
		var lamps: Dictionary = {}
		for side in [-1.0, 1.0]:
			var key: String = "L" if side < 0.0 else "R"
			lamps["ind_f" + key] = box(node, Vector3(side * 0.72, 0.72, -2.01), Vector3(0.28, 0.14, 0.04), unshaded(Color(0.35, 0.2, 0.05)))
			lamps["ind_r" + key] = box(node, Vector3(side * 0.72, 0.78, 2.01), Vector3(0.28, 0.14, 0.04), unshaded(Color(0.35, 0.2, 0.05)))
			lamps["brake" + key] = box(node, Vector3(side * 0.45, 0.78, 2.01), Vector3(0.34, 0.14, 0.04), unshaded(Color(0.35, 0.05, 0.05)))
			lamps["head" + key] = box(node, Vector3(side * 0.45, 0.72, -2.01), Vector3(0.4, 0.16, 0.04), unshaded(Color(0.9, 0.92, 0.85)))
		var car: Dictionary = {
			"node": node, "pts": pts, "length": length,
			"s": length * float(i / routes.size()) / 4.0 + rng.randf_range(0.0, 8.0),
			"speed": 0.0, "limit_kmh": float(route["limit"]),
			# Personality (somewhat sloppy, never reckless).
			"speed_factor": rng.randf_range(0.82, 1.08),
			"gap_m": rng.randf_range(3.5, 7.0),
			"reaction_s": rng.randf_range(0.3, 0.9),
			"indicate_m": rng.randf_range(12.0, 30.0),
			"omit_indicator": rng.randf() < 0.15,
			"stop_offset_m": rng.randf_range(-0.8, 0.4),
			"wobble_m": rng.randf_range(0.0, 0.22),
			"wobble_phase": rng.randf_range(0.0, TAU),
			"lamps": lamps, "braking": false, "indicator": 0,
			"stop_state": {}, "delayed_target": 0.0, "delay_t": 0.0,
			"pos": Vector2.ZERO, "heading": 0.0,
		}
		cars.append(car)
	set_density(density)
	_update_car_nodes(0.0)

func _person(parent: Node, colour: Color, height: float = 1.65) -> Dictionary:
	var node := Node3D.new()
	parent.add_child(node)
	var body := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.17
	cm.height = height * 0.72
	cm.material = mat(colour, 0.85)
	body.mesh = cm
	body.position.y = height * 0.52
	node.add_child(body)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.12
	sm.height = 0.24
	sm.material = mat(Color(0.85, 0.68, 0.55), 0.7)
	head.mesh = sm
	head.position.y = height * 0.93
	node.add_child(head)
	return {"node": node}

func _build_peds() -> void:
	# Walkers on shopping-street sidewalks + signal-2 crosswalk crossers
	# (signal-obeying and hesitating variants) + residential walkers.
	var defs: Array = [
		{"a": Vector2(112, -21.5), "b": Vector2(158, -21.5), "speed": 1.3, "kind": "walk"},
		{"a": Vector2(158, -14.5), "b": Vector2(112, -14.5), "speed": 1.1, "kind": "walk"},
		{"a": Vector2(65.5, 5.5), "b": Vector2(74.5, 5.5), "speed": 1.25, "kind": "cross_ns"},
		{"a": Vector2(74.5, -5.5), "b": Vector2(65.5, -5.5), "speed": 1.0, "kind": "cross_ns_hesitate"},
		{"a": Vector2(112, 10.8), "b": Vector2(158, 10.8), "speed": 1.2, "kind": "walk"},
		{"a": Vector2(131.8, -46), "b": Vector2(131.8, 46), "speed": 1.35, "kind": "walk"},
		{"a": Vector2(13.2, -46), "b": Vector2(13.2, 46), "speed": 1.15, "kind": "walk"},
		{"a": Vector2(75.5, 3.5), "b": Vector2(75.5, -3.5), "speed": 1.4, "kind": "cross_ew"},
	]
	var colours: Array = [Color(0.7, 0.3, 0.3), Color(0.3, 0.4, 0.7), Color(0.85, 0.75, 0.4),
		Color(0.4, 0.6, 0.4), Color(0.6, 0.4, 0.65), Color(0.8, 0.55, 0.35),
		Color(0.35, 0.35, 0.4), Color(0.75, 0.65, 0.75)]
	for i in range(defs.size()):
		var d: Dictionary = defs[i]
		var p: Dictionary = _person(self, colours[i % colours.size()], rng.randf_range(1.5, 1.78))
		p.merge(d)
		p["t"] = rng.randf()
		p["dir"] = 1.0
		p["wait_s"] = 0.0
		p["pos"] = Vector2.ZERO
		peds.append(p)

func _build_cyclists() -> void:
	# Left-edge road riding (normal), one pavement rider, one wrong-way.
	var defs: Array = [
		{"pts": _route(["narrow_n", "town_n_mid", "town_ne", "town_se", "town_s_mid", "narrow_s"], 2.55), "speed": 4.2, "kind": "road"},
		{"pts": _route(["shop_w", "shop_e", "res_e", "res_w"], 2.3), "speed": 3.6, "kind": "road"},
		{"pts": _route(["town_ne", "east_ne", "east_se", "town_se"], -2.55), "speed": 3.9, "kind": "wrong_way"},
		{"pts": [Vector2(112, -21.8), Vector2(158, -21.8), Vector2(158, -14.2), Vector2(112, -14.2)], "speed": 2.8, "kind": "pavement"},
	]
	for d in defs:
		var node := Node3D.new()
		add_child(node)
		for wz in [-0.55, 0.55]:
			var wheel := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.3
			tm.outer_radius = 0.34
			tm.material = mat(Color(0.1, 0.1, 0.12), 0.8)
			wheel.mesh = tm
			wheel.position = Vector3(0, 0.34, wz)
			wheel.rotation.y = PI / 2.0
			node.add_child(wheel)
		box(node, Vector3(0, 0.55, 0), Vector3(0.05, 0.05, 1.0), mat(Color(0.25, 0.35, 0.6), 0.4))
		var rider: Dictionary = _person(node, Color(0.85, 0.6, 0.25), 1.65)
		rider["node"].position = Vector3(0, 0.55, 0.12)
		rider["node"].rotation.x = deg_to_rad(18.0)
		var c: Dictionary = {"node": node, "pts": d["pts"], "speed": float(d["speed"]),
			"kind": d["kind"], "s": rng.randf_range(0.0, 60.0), "pos": Vector2.ZERO, "heading": 0.0}
		c["length"] = _route_length(c["pts"])
		cyclists.append(c)

func _build_train() -> void:
	# 2-car train on the crossing rails (x direction at z=CROSSING_Z).
	# Synced to course_map crossing cycle: warning lamps flash for the
	# last 8 s of each 24 s cycle; the train passes during that window.
	train_node = Node3D.new()
	add_child(train_node)
	for car_i in range(2):
		var base_x: float = float(car_i) * 20.5
		box(train_node, Vector3(base_x, 1.9, 0), Vector3(20.0, 2.9, 2.8), mat(Color(0.75, 0.78, 0.8), 0.35))
		box(train_node, Vector3(base_x, 2.45, 0), Vector3(19.6, 0.8, 2.84), mat(Color(0.15, 0.25, 0.4), 0.25))
		box(train_node, Vector3(base_x, 1.05, 0), Vector3(20.0, 0.35, 2.84), mat(Color(0.2, 0.45, 0.75), 0.4))
		for bx in [-7.5, 7.5]:
			box(train_node, Vector3(base_x + bx, 0.35, 0), Vector3(2.6, 0.7, 2.2), mat(Color(0.15, 0.15, 0.17), 0.8))
	train_node.visible = false

# ------------------------------------------------------------------ update
func update_traffic(delta: float, p_pos: Vector2, p_heading: float, p_speed: float, p_indicator: int = 0) -> void:
	if not enabled:
		return
	time_s += delta
	player_pos = p_pos
	player_heading = p_heading
	player_speed = p_speed
	player_indicator = p_indicator
	_update_cars(delta)
	_update_peds(delta)
	_update_cyclists(delta)
	_update_train()

func _target_speed_for(car: Dictionary) -> float:
	# Cruise target with reaction delay applied by caller.
	var limit: float = float(car["limit_kmh"]) / 3.6 * float(car["speed_factor"])
	# Slow for upcoming turn (lateral comfort ~2.2 m/s^2).
	var turn: float = absf(_route_turn(car["pts"], car["s"], 14.0))
	if turn > 0.35:
		limit = minf(limit, 4.5)
	elif turn > 0.15:
		limit = minf(limit, 6.5)
	return limit

func _stop_distance_ahead(car: Dictionary) -> float:
	## Distance to the nearest required stop point ahead (signal red/
	## yellow, stop sign not yet served, crossing warning, pedestrian
	## on crossing, player ahead). INF when clear.
	var best: float = INF
	var pos: Vector2 = car["pos"]
	var heading: float = car["heading"]
	var fwd := Vector2(-sin(heading), -cos(heading))
	# Signals.
	for sig in SIGNALS:
		var to_c: Vector2 = sig["centre"] - pos
		var along: float = to_c.dot(fwd)
		var lateral: float = absf(to_c.dot(Vector2(cos(heading), -sin(heading))))
		if along > 0.0 and along < 45.0 and lateral < 4.5:
			var axis: String = "NS" if absf(fwd.y) > absf(fwd.x) else "EW"
			var state: String = course_map.signal_state(axis, course_map.map_time, float(sig["offset"]))
			if state == "red":
				# Stop at the line; if already past it but not yet in the
				# box, still stop before the box rather than creeping in.
				var stop_at: float = along - (float(sig["half"]) + 2.2 + float(car["stop_offset_m"]))
				best = minf(best, maxf(stop_at, 0.0))
			elif state == "yellow":
				var stop_at_y: float = along - (float(sig["half"]) + 2.2 + float(car["stop_offset_m"]))
				# Dilemma zone: proceed only if a comfortable stop is
				# no longer possible (real yellow behaviour).
				var need: float = float(car["speed"]) * float(car["speed"]) / (2.0 * 2.5)
				if stop_at_y > need:
					best = minf(best, stop_at_y)
	# Stop signs: must fully stop once per approach.
	for i in range(STOPS.size()):
		var st: Dictionary = STOPS[i]
		if absf(wrapf(heading - float(st["h"]), -PI, PI)) > 0.5:
			continue
		var to_p: Vector2 = st["p"] - pos
		var along2: float = to_p.dot(fwd)
		var lateral2: float = absf(to_p.dot(Vector2(cos(heading), -sin(heading))))
		if along2 > -2.0 and along2 < 30.0 and lateral2 < 2.2:
			var served: bool = bool(car["stop_state"].get(i, false))
			if not served:
				best = minf(best, maxf(along2 + float(car["stop_offset_m"]), 0.0))
				if along2 < 1.2 and float(car["speed"]) < 0.15:
					car["stop_state"][i] = true
					car["stop_timer"] = 0.8
		elif along2 < -6.0:
			car["stop_state"][i] = false
	# Level crossing: stop while warning active (school arterial).
	if course_map.crossing_active(course_map.map_time):
		var to_x: Vector2 = Vector2(-81.75, 52.0) - pos
		var along3: float = to_x.dot(fwd)
		if absf(wrapf(heading, -PI, PI)) < 0.5 and along3 > 0.0 and along3 < 40.0 and absf(pos.x + 81.75) < 3.0:
			best = minf(best, maxf(along3 - 5.5, 0.0))
	# Right-turn yielding （右折譲り, 道路交通法第37条：対向直進・左折優先）.
	# A car intending to turn right at a signal waits for oncoming
	# straight/left-turning traffic (cars and the player). Opposite
	# right-turners do not block each other (both may turn together),
	# which also prevents mutual-yield deadlock. The wait point is
	# just before the intersection centre, as in real driving: enter
	# on green, wait, turn when the oncoming lane clears. On yellow
	# with oncoming stopped, proceed to clear the intersection.
	car["yielding"] = false
	if _route_turn(car["pts"], car["s"], 26.0) < -0.45:
		for sig in SIGNALS:
			var to_c2: Vector2 = sig["centre"] - pos
			var along_y: float = to_c2.dot(fwd)
			var lateral_y: float = absf(to_c2.dot(Vector2(cos(heading), -sin(heading))))
			if along_y < -1.0 or along_y > 30.0 or lateral_y > 4.5:
				continue
			var axis_y: String = "NS" if absf(fwd.y) > absf(fwd.x) else "EW"
			if course_map.signal_state(axis_y, course_map.map_time, float(sig["offset"])) == "red":
				continue
			var blocked: bool = false
			for other in cars:
				if other["node"] == car["node"]:
					continue
				var o_fwd := Vector2(-sin(float(other["heading"])), -cos(float(other["heading"])))
				if o_fwd.dot(fwd) > -0.7:
					continue  # not oncoming
				var o_to_c: Vector2 = sig["centre"] - other["pos"]
				var o_along: float = o_to_c.dot(o_fwd)
				var o_lat: float = absf(o_to_c.dot(Vector2(cos(float(other["heading"])), -sin(float(other["heading"])))))
				if o_along < -2.0 or o_along > 42.0 or o_lat > 4.5:
					continue
				if _route_turn(other["pts"], other["s"], 26.0) < -0.45:
					continue  # opposite right-turner: turn together
				# Time for oncoming to clear; stopped far cars do not block.
				if float(other["speed"]) > 0.6 or o_along < 14.0:
					blocked = true
			# Player oncoming (straight unless indicating right).
			var p_fwd := Vector2(-sin(player_heading), -cos(player_heading))
			if p_fwd.dot(fwd) < -0.7 and player_indicator != -1:
				var p_to_c: Vector2 = sig["centre"] - player_pos
				var p_along: float = p_to_c.dot(p_fwd)
				var p_lat: float = absf(p_to_c.dot(Vector2(cos(player_heading), -sin(player_heading))))
				if p_along > -2.0 and p_along < 42.0 and p_lat < 4.5 and (absf(player_speed) > 0.6 or p_along < 14.0):
					blocked = true
			if blocked:
				car["yielding"] = true
				# Wait point: before centre, past the stop line if entered.
				best = minf(best, maxf(along_y - 1.2, 0.0))
	# Pedestrians on/near the road ahead.
	for ped in peds:
		var to_ped: Vector2 = ped["pos"] - pos
		var along4: float = to_ped.dot(fwd)
		var lateral4: float = absf(to_ped.dot(Vector2(cos(heading), -sin(heading))))
		if along4 > 0.0 and along4 < 22.0 and lateral4 < 2.4:
			best = minf(best, maxf(along4 - 4.5, 0.0))
	# Player ahead in lane.
	var to_player: Vector2 = player_pos - pos
	var along5: float = to_player.dot(fwd)
	var lateral5: float = absf(to_player.dot(Vector2(cos(heading), -sin(heading))))
	if along5 > 0.0 and along5 < 30.0 and lateral5 < 2.0:
		best = minf(best, maxf(along5 - 6.0, 0.0))
	# Cyclists ahead.
	for cyc in cyclists:
		var to_c2: Vector2 = cyc["pos"] - pos
		var along6: float = to_c2.dot(fwd)
		var lateral6: float = absf(to_c2.dot(Vector2(cos(heading), -sin(heading))))
		if along6 > 0.0 and along6 < 25.0 and lateral6 < 1.8:
			best = minf(best, maxf(along6 - 5.0, 0.0))
	return best

func _update_cars(delta: float) -> void:
	for idx in range(cars.size()):
		var car: Dictionary = cars[idx]
		if idx >= density:
			continue
		var pose: Dictionary = _route_pose(car["pts"], car["s"])
		car["pos"] = pose["pos"]
		car["heading"] = pose["heading"]
		# Desired speed: cruise, limited by stop point (comfort decel
		# 2.0 m/s^2 profile) and by the car ahead on the same route.
		var desired: float = _target_speed_for(car)
		var stop_d: float = _stop_distance_ahead(car)
		if bool(car.get("yielding", false)) and not bool(car.get("was_yielding", false)):
			yield_events += 1
		car["was_yielding"] = bool(car.get("yielding", false))
		if stop_d < INF:
			desired = minf(desired, sqrt(2.0 * 2.0 * maxf(stop_d, 0.0)))
			if stop_d < 0.35:
				desired = 0.0
		for j in range(cars.size()):
			if j == idx or j >= density:
				continue
			var other: Dictionary = cars[j]
			if other["pts"] != car["pts"]:
				continue
			var gap_s: float = fmod(float(other["s"]) - float(car["s"]), float(car["length"]))
			if gap_s < 0.0:
				gap_s += float(car["length"])
			var bumper_gap: float = gap_s - 4.4
			if bumper_gap < 30.0:
				var follow: float = float(other["speed"]) + maxf(bumper_gap - float(car["gap_m"]), 0.0) * 0.45
				desired = minf(desired, maxf(follow, 0.0))
		# Reaction delay: desired speed is adopted after reaction_s.
		car["delay_t"] = float(car["delay_t"]) + delta
		if float(car["delay_t"]) >= float(car["reaction_s"]) or desired < float(car["delayed_target"]):
			# Braking reacts faster than accelerating (still delayed for
			# the first response via delay_t reset below).
			car["delayed_target"] = desired
			car["delay_t"] = 0.0
		var target: float = float(car["delayed_target"])
		var speed: float = float(car["speed"])
		var accel: float
		if target > speed:
			accel = minf(1.6, (target - speed) * 0.8)
		else:
			accel = maxf(-4.5, (target - speed) * 1.6)
		# Stop-sign dwell.
		if float(car.get("stop_timer", 0.0)) > 0.0:
			car["stop_timer"] = float(car["stop_timer"]) - delta
			accel = minf(accel, -speed * 4.0)
			target = 0.0
		speed = maxf(speed + accel * delta, 0.0)
		car["braking"] = accel < -0.35 or (speed < 0.1 and stop_d < 3.0)
		car["speed"] = speed
		car["s"] = fmod(float(car["s"]) + speed * delta, float(car["length"]))
		# Indicator: turn within indicate_m ahead.
		var turn_ahead: float = _route_turn(car["pts"], car["s"], float(car["indicate_m"]))
		car["indicator"] = 0
		if not bool(car["omit_indicator"]):
			if turn_ahead > 0.45:
				car["indicator"] = 1
			elif turn_ahead < -0.45:
				car["indicator"] = -1
	_update_car_nodes(delta)

func _update_car_nodes(_delta: float) -> void:
	var blink_on: bool = fmod(time_s, 0.9) < 0.5
	for idx in range(cars.size()):
		var car: Dictionary = cars[idx]
		var pose: Dictionary = _route_pose(car["pts"], car["s"])
		car["pos"] = pose["pos"]
		car["heading"] = pose["heading"]
		var heading: float = pose["heading"]
		var right := Vector2(cos(heading), -sin(heading))
		var wobble: float = sin(time_s * 0.7 + float(car["wobble_phase"])) * float(car["wobble_m"])
		var pos: Vector2 = pose["pos"] + right * wobble
		var node: Node3D = car["node"]
		node.position = Vector3(pos.x, course_map.elevation_at(pos), pos.y)
		node.rotation.y = heading
		var lamps: Dictionary = car["lamps"]
		for key in ["L", "R"]:
			var ind_on: bool = blink_on and ((key == "L" and int(car["indicator"]) == 1) or (key == "R" and int(car["indicator"]) == -1))
			var ind_c: Color = Color(1.0, 0.62, 0.08) if ind_on else Color(0.35, 0.2, 0.05)
			(lamps["ind_f" + key] as MeshInstance3D).material_override = unshaded(ind_c)
			(lamps["ind_r" + key] as MeshInstance3D).material_override = unshaded(ind_c)
			var brake_c: Color = Color(1.0, 0.1, 0.1) if bool(car["braking"]) else (Color(0.75, 0.08, 0.08) if headlights_on else Color(0.35, 0.05, 0.05))
			(lamps["brake" + key] as MeshInstance3D).material_override = unshaded(brake_c)
			(lamps["head" + key] as MeshInstance3D).material_override = unshaded(Color(1.0, 0.97, 0.85) if headlights_on else Color(0.55, 0.57, 0.52))

func _update_peds(delta: float) -> void:
	for ped in peds:
		var a: Vector2 = ped["a"]
		var b: Vector2 = ped["b"]
		var kind: String = ped["kind"]
		var may_cross: bool = true
		if kind.begins_with("cross"):
			# Pedestrian signal follows the parallel traffic axis: crossing
			# the NS road (walking EW) goes with NS green.
			var axis: String = "NS" if kind.begins_with("cross_ns") else "EW"
			var state: String = course_map.signal_state(axis, course_map.map_time, 8.0)
			var at_curb: bool = float(ped["t"]) < 0.06 or float(ped["t"]) > 0.94
			may_cross = state == "green" or not at_curb
			if kind.ends_with("hesitate") and at_curb and state == "green":
				# Hesitating variant: waits a beat, looks, then goes.
				ped["wait_s"] = float(ped["wait_s"]) + delta
				may_cross = float(ped["wait_s"]) > 1.6
			elif state != "green":
				ped["wait_s"] = 0.0
		if may_cross:
			var seg_len: float = a.distance_to(b)
			ped["t"] = float(ped["t"]) + float(ped["dir"]) * float(ped["speed"]) * delta / seg_len
			if float(ped["t"]) > 1.0:
				ped["t"] = 1.0
				ped["dir"] = -1.0
				ped["wait_s"] = 0.0
			elif float(ped["t"]) < 0.0:
				ped["t"] = 0.0
				ped["dir"] = 1.0
				ped["wait_s"] = 0.0
		var pos: Vector2 = a.lerp(b, float(ped["t"]))
		ped["pos"] = pos
		var node: Node3D = ped["node"]
		var bob: float = absf(sin(time_s * 5.2 + float(ped["t"]) * 40.0)) * 0.035 if may_cross else 0.0
		node.position = Vector3(pos.x, bob, pos.y)
		var d: Vector2 = (b - a).normalized() * float(ped["dir"])
		node.rotation.y = atan2(-d.x, -d.y)

func _update_cyclists(delta: float) -> void:
	for cyc in cyclists:
		# Slow/stop if player or car directly ahead.
		var pose: Dictionary = _route_pose(cyc["pts"], cyc["s"])
		var heading: float = pose["heading"]
		var fwd := Vector2(-sin(heading), -cos(heading))
		var speed: float = float(cyc["speed"])
		var to_player: Vector2 = player_pos - pose["pos"]
		if to_player.dot(fwd) > 0.0 and to_player.dot(fwd) < 7.0 and absf(to_player.dot(Vector2(cos(heading), -sin(heading)))) < 1.6:
			speed = 0.0
		cyc["s"] = fmod(float(cyc["s"]) + speed * delta, float(cyc["length"]))
		pose = _route_pose(cyc["pts"], cyc["s"])
		cyc["pos"] = pose["pos"]
		cyc["heading"] = pose["heading"]
		var node: Node3D = cyc["node"]
		node.position = Vector3(pose["pos"].x, 0.0, pose["pos"].y)
		node.rotation.y = pose["heading"]

func _update_train() -> void:
	# Warning window: last 8 s of the 24 s cycle. Train enters 1.5 s
	# after warning starts, crosses at ~14 m/s, gone before lamps stop.
	var phase: float = fmod(course_map.map_time, course_map.CROSSING_CYCLE_S)
	var warn_start: float = course_map.CROSSING_CYCLE_S - 8.0
	if phase >= warn_start + 1.5:
		var t: float = phase - (warn_start + 1.5)
		train_x = -150.0 + t * 16.0
		train_node.visible = train_x < 40.0
		train_node.position = Vector3(train_x, 0.0, course_map.CROSSING_Z)
	else:
		train_node.visible = false
		train_x = -999.0

## Player contact check vs traffic (OBB approx as circles per actor).
## Returns actor name or "".
func player_contact(p_pos: Vector2) -> String:
	if not enabled:
		return ""
	for idx in range(mini(density, cars.size())):
		if p_pos.distance_to(cars[idx]["pos"]) < 3.4:
			return "ほかの車"
	for ped in peds:
		if p_pos.distance_to(ped["pos"]) < 1.6:
			return "歩行者"
	for cyc in cyclists:
		if p_pos.distance_to(cyc["pos"]) < 1.9:
			return "自転車"
	if train_node.visible and absf(p_pos.y - course_map.CROSSING_Z) < 2.2 and p_pos.x > train_x - 2.0 and p_pos.x < train_x + 43.0:
		return "列車"
	return ""

# ------------------------------------------------------------------ self-test
## Deterministic checks run by main --self-test. Uses a fresh instance
## state: simulate 90 s at 10 Hz with player parked at start.
func run_self_test() -> Dictionary:
	var saved_density: int = density
	var saved_enabled: bool = enabled
	enabled = true
	set_density(12)
	var min_gap: float = INF
	var red_runs: int = 0
	var was_inside: Dictionary = {}
	var contacts: int = 0
	yield_events = 0
	var start_pos := Vector2(-81.75, 62.0)
	for step in range(900):
		update_traffic(0.1, start_pos, 0.0, 0.0)
		course_map.update_map(0.1)
		if player_contact(start_pos) != "":
			contacts += 1
		for i in range(density):
			var car: Dictionary = cars[i]
			# Same-route following gap.
			for j in range(density):
				if i == j or cars[j]["pts"] != car["pts"]:
					continue
				var gap_s: float = fmod(float(cars[j]["s"]) - float(car["s"]), float(car["length"]))
				if gap_s < 0.0:
					gap_s += float(car["length"])
				if gap_s < float(car["length"]) * 0.5:
					min_gap = minf(min_gap, gap_s - 4.4)
			# Red-light running: inside signal box on red at speed.
			for si in range(SIGNALS.size()):
				var sig: Dictionary = SIGNALS[si]
				var inside: bool = car["pos"].distance_to(sig["centre"]) < float(sig["half"])
				var key: String = "%d:%d" % [i, si]
				# Entering the box on red is the violation; being caught
				# inside when it turns red after a legal yellow entry is not.
				if inside and not bool(was_inside.get(key, false)) and float(car["speed"]) > 1.0:
					var fwd := Vector2(-sin(float(car["heading"])), -cos(float(car["heading"])))
					var axis: String = "NS" if absf(fwd.y) > absf(fwd.x) else "EW"
					if course_map.signal_state(axis, course_map.map_time, float(sig["offset"])) == "red":
						red_runs += 1
				was_inside[key] = inside
	var train_seen: bool = false
	for step in range(300):
		course_map.update_map(0.1)
		_update_train()
		if train_node.visible and absf(train_x + 80.0) < 25.0:
			train_seen = true
	set_density(saved_density)
	enabled = saved_enabled
	return {"min_gap_m": min_gap, "red_runs": red_runs,
		"player_contacts": contacts, "train_seen": train_seen,
		"cars": 12, "peds": peds.size(), "cyclists": cyclists.size(),
		"yield_events": yield_events}
