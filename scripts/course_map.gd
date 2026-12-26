class_name CourseMap
extends Node3D
## M2 map: driving school (west) + town (east), built from code as data.
##
## Layout follows the approved v3 plan (docs/research-driving-school-course.md):
## school dimensions are the legal standards for designated driving schools
## (loop 8 m, arterial 7 m cross, S-curve/crank 3.5 m, direction-change
## 3.5x5 m, parallel 2.2x7.5 m, slope gentle 7% / steep 11%, height 1.54 m).
## Coordinates: metres, x = east, z = south (north = -Z, heading 0 = north).
## Roads are stored as centreline polylines + width (the lane-network seed
## for M3 traffic) and as a node graph whose connectivity is self-tested.

var roads: Array = []            # {name, points: Array[Vector2], width, centre_line}
var obstacles_obb: Array = []    # {centre: Vector2, half: Vector2, angle: float, name}
var obstacles_circle: Array = [] # {centre: Vector2, radius: float, name}
var graph_nodes: Dictionary = {} # id -> Vector2
var graph_edges: Array = []      # [id_a, id_b]
var signal_lamps: Array = []     # {mesh, axis, colour, offset}
var crossing_lamps: Array = []   # {mesh, phase}
var crossing_arms: Array = []    # {pivot, dir} barrier arms (M3 animation)
var street_lamp_lights: Array = []  # OmniLight3D, M4 dusk/night
var road_material: StandardMaterial3D
var map_time: float = 0.0
var _road_draw_index: int = 0

const SIGNAL_CYCLE_S: float = 32.0
const CROSSING_CYCLE_S: float = 24.0
# Slope profile on the south loop (z = 70): x -> height control points.
# Gentle 7% up eastward, 4 m summit flat, steep 11% down. Height 1.54 m.
const SLOPE_POINTS: Array = [[-124.0, 0.0], [-102.0, 1.54], [-98.0, 1.54], [-84.0, 0.0]]
const SLOPE_Z: float = 70.0
const CROSSING_Z: float = 52.0

# ------------------------------------------------------------------ helpers

func mat(color: Color, roughness: float = 0.9) -> StandardMaterial3D:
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

func box(pos: Vector3, size: Vector3, material: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	add_child(mi)
	return mi

func cylinder(pos: Vector3, radius: float, height: float, material: Material,
		rot: Vector3 = Vector3.ZERO, top_radius: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	add_child(mi)
	return mi

func sphere(pos: Vector3, radius: float, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.material = material
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
	return mi

## Flat ground quad strip segment from a to b (Vector2 xz), given width/height.
func ground_strip(a: Vector2, b: Vector2, width: float, top_y: float, material: Material,
		extra_len: float = 0.0) -> void:
	var d: Vector2 = b - a
	var len: float = d.length() + extra_len
	if len < 0.01:
		return
	var mid: Vector2 = (a + b) * 0.5
	var yaw: float = atan2(-d.y, d.x)  # box local +X along d; Godot yaw about Y
	# Box X axis after rotation.y = yaw is (cos yaw, 0, -sin yaw); want (d.x, d.y)/|d|
	# in xz, so -sin(yaw) = d.y/|d| and cos(yaw) = d.x/|d|.
	box(Vector3(mid.x, top_y - 0.02, mid.y), Vector3(len, 0.04, width), material,
		Vector3(0, yaw, 0))

func add_obstacle_obb(centre: Vector2, half: Vector2, angle: float, name: String) -> void:
	obstacles_obb.append({"centre": centre, "half": half, "angle": angle, "name": name})

func add_obstacle_circle(centre: Vector2, radius: float, name: String) -> void:
	obstacles_circle.append({"centre": centre, "radius": radius, "name": name})

# ------------------------------------------------------------------ slope

func elevation_at(p: Vector2) -> float:
	if absf(p.y - SLOPE_Z) > 5.5:
		return 0.0
	var x: float = p.x
	if x <= SLOPE_POINTS[0][0] or x >= SLOPE_POINTS[SLOPE_POINTS.size() - 1][0]:
		return 0.0
	for i in range(SLOPE_POINTS.size() - 1):
		var x0: float = SLOPE_POINTS[i][0]
		var x1: float = SLOPE_POINTS[i + 1][0]
		if x >= x0 and x <= x1:
			var t: float = (x - x0) / (x1 - x0)
			return lerpf(float(SLOPE_POINTS[i][1]), float(SLOPE_POINTS[i + 1][1]), t)
	return 0.0

## Gradient (dh/dx, dh/dz). Only the slope strip has elevation.
func gradient_at(p: Vector2) -> Vector2:
	if absf(p.y - SLOPE_Z) > 5.5:
		return Vector2.ZERO
	var x: float = p.x
	for i in range(SLOPE_POINTS.size() - 1):
		var x0: float = SLOPE_POINTS[i][0]
		var x1: float = SLOPE_POINTS[i + 1][0]
		if x > x0 and x < x1:
			return Vector2((float(SLOPE_POINTS[i + 1][1]) - float(SLOPE_POINTS[i][1])) / (x1 - x0), 0.0)
	return Vector2.ZERO

## Grade (rise per metre) along the car's forward direction. + = uphill.
func grade_along(pos: Vector3, heading: float) -> float:
	var g: Vector2 = gradient_at(Vector2(pos.x, pos.z))
	var fwd := Vector2(-sin(heading), -cos(heading))
	return g.dot(fwd)

# ------------------------------------------------------------------ signals

## axis: "NS" (traffic travelling north/south) or "EW". Returns green/yellow/red.
func signal_state(axis: String, t: float, offset: float) -> String:
	var phase: float = fmod(t + offset, SIGNAL_CYCLE_S)
	if axis == "NS":
		if phase < 12.0:
			return "green"
		if phase < 15.0:
			return "yellow"
		return "red"
	else:
		if phase >= 16.0 and phase < 28.0:
			return "green"
		if phase >= 28.0 and phase < 31.0:
			return "yellow"
		return "red"

## Barrier arm lowering fraction 0 (raised) .. 1 (horizontal).
## Real sequence: warning lamps/bell start, arms lower over a few
## seconds, stay down while the train passes, rise after it clears.
## Cycle: warning at phase 16, train at the crossing ~21.9, lamps
## stop at 24. Arms lower 16.3-18.8, hold, rise 23.2-25.2 (wrap).
func barrier_fraction_at(t: float) -> float:
	var phase: float = fmod(t, CROSSING_CYCLE_S)
	var q: float = phase if phase >= 16.0 else phase + CROSSING_CYCLE_S
	if q < 16.3 or q >= 25.2:
		return 0.0
	if q < 18.8:
		return smoothstep(16.3, 18.8, q)
	if q < 23.2:
		return 1.0
	return 1.0 - smoothstep(23.2, 25.2, q)

func crossing_active(t: float) -> bool:
	# Flashing for the last 8 s of each 24 s cycle (train approaching).
	# No train yet (M3+); the lights/bell visual cycle is the M2 placeholder.
	return fmod(t, CROSSING_CYCLE_S) >= CROSSING_CYCLE_S - 8.0

func update_map(delta: float) -> void:
	map_time += delta
	for lamp in signal_lamps:
		var state: String = signal_state(lamp["axis"], map_time, lamp["offset"])
		var on: bool = state == lamp["colour"]
		var c: Color = lamp["on_colour"] if on else lamp["off_colour"]
		(lamp["mesh"] as MeshInstance3D).material_override = unshaded(c)
	var active: bool = crossing_active(map_time)
	var blink: bool = fmod(map_time, 1.0) < 0.5
	for lamp in crossing_lamps:
		var on: bool = active and (blink == (lamp["phase"] == 0))
		(lamp["mesh"] as MeshInstance3D).material_override = \
			unshaded(Color(1.0, 0.08, 0.08) if on else Color(0.3, 0.04, 0.04))
	var frac: float = barrier_fraction_at(map_time)
	for arm in crossing_arms:
		# Raised 80 deg -> horizontal across the approach lane.
		(arm["pivot"] as Node3D).rotation.z = float(arm["dir"]) * deg_to_rad(80.0) * (1.0 - frac)

# ------------------------------------------------------------------ queries

func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)

## How far outside the road surface the point is (<= 0 = on a road).
func offroad_distance(p: Vector2) -> float:
	var best: float = 1e9
	for road in roads:
		var pts: Array = road["points"]
		for i in range(pts.size() - 1):
			var d: float = _point_segment_distance(p, pts[i], pts[i + 1]) - float(road["width"]) * 0.5
			best = minf(best, d)
	# Parking lot surface counts as road.
	var lot := Rect2(82.0, 14.0, 16.0, 25.0)
	if lot.has_point(p):
		best = minf(best, -1.0)
	else:
		var dx: float = maxf(maxf(lot.position.x - p.x, 0.0), p.x - (lot.position.x + lot.size.x))
		var dz: float = maxf(maxf(lot.position.y - p.y, 0.0), p.y - (lot.position.y + lot.size.y))
		best = minf(best, Vector2(dx, dz).length())
	# Direction-change bays and parallel bay count as road.
	for bay in [Rect2(-59.75, -41.75, 3.5, 5.0), Rect2(-45.75, -33.25, 3.5, 5.0),
			Rect2(-62.0, 40.5, 7.5, 2.2)]:
		if bay.has_point(p):
			best = minf(best, -1.0)
	return best

func location_name(p: Vector2) -> String:
	var best: float = 1e9
	var best_name: String = ""
	for road in roads:
		var pts: Array = road["points"]
		for i in range(pts.size() - 1):
			var d: float = _point_segment_distance(p, pts[i], pts[i + 1]) - float(road["width"]) * 0.5
			if d < best:
				best = d
				best_name = road["name"]
	if Rect2(82.0, 14.0, 16.0, 25.0).has_point(p):
		return "駐車場"
	return best_name if best < 2.0 else "コース外"

func reachable_node_count() -> int:
	if graph_nodes.is_empty():
		return 0
	var adj: Dictionary = {}
	for id in graph_nodes.keys():
		adj[id] = []
	for e in graph_edges:
		adj[e[0]].append(e[1])
		adj[e[1]].append(e[0])
	var start: String = graph_nodes.keys()[0]
	var seen: Dictionary = {start: true}
	var queue: Array = [start]
	while not queue.is_empty():
		var cur: String = queue.pop_back()
		for nxt in adj[cur]:
			if not seen.has(nxt):
				seen[nxt] = true
				queue.append(nxt)
	return seen.size()

# ------------------------------------------------------------------ collision
# 2D OBB (car body) vs OBB / circle obstacles. Push-out along the minimum
# penetration axis; the caller damps speed and reports contact. No damage.

func _obb_axes(angle: float) -> Array:
	# angle = heading convention: forward = (-sin, -cos), right = (cos, -sin) in xz.
	var fwd := Vector2(-sin(angle), -cos(angle))
	var right := Vector2(cos(angle), -sin(angle))
	return [right, fwd]

func _obb_radius(half: Vector2, axes: Array, axis: Vector2) -> float:
	return half.x * absf((axes[0] as Vector2).dot(axis)) + half.y * absf((axes[1] as Vector2).dot(axis))

## Returns {hit, name, push: Vector2} for the car body at pos/heading.
## Body: rear-axle origin, extends front_m ahead, rear_m behind, half_w wide.
func collide(pos: Vector3, heading: float, half_w: float, front_m: float, rear_m: float) -> Dictionary:
	var fwd := Vector2(-sin(heading), -cos(heading))
	var centre: Vector2 = Vector2(pos.x, pos.z) + fwd * ((front_m - rear_m) * 0.5)
	var half := Vector2(half_w, (front_m + rear_m) * 0.5)
	var axes: Array = _obb_axes(heading)
	var best_push := Vector2.ZERO
	var best_name: String = ""
	var best_pen: float = 0.0
	var best_centre := Vector2.ZERO
	for ob in obstacles_obb:
		var oc: Vector2 = ob["centre"]
		if centre.distance_squared_to(oc) > 900.0:
			continue
		var oh: Vector2 = ob["half"]
		var oaxes: Array = _obb_axes(float(ob["angle"]))
		var delta: Vector2 = centre - oc
		var min_pen: float = 1e9
		var min_axis := Vector2.ZERO
		var separated: bool = false
		for axis_v in [axes[0], axes[1], oaxes[0], oaxes[1]]:
			var axis: Vector2 = axis_v
			var dist: float = delta.dot(axis)
			var overlap: float = _obb_radius(half, axes, axis) + _obb_radius(oh, oaxes, axis) - absf(dist)
			if overlap <= 0.0:
				separated = true
				break
			if overlap < min_pen:
				min_pen = overlap
				min_axis = axis * (1.0 if dist >= 0.0 else -1.0)
		if not separated and min_pen > best_pen:
			best_pen = min_pen
			best_push = min_axis * min_pen
			best_name = ob["name"]
			best_centre = oc
	for ob in obstacles_circle:
		var oc: Vector2 = ob["centre"]
		if centre.distance_squared_to(oc) > 100.0:
			continue
		# Circle centre in car-local (right, forward) coordinates.
		var rel: Vector2 = oc - centre
		var local := Vector2(rel.dot(axes[0]), rel.dot(axes[1]))
		var clamped := Vector2(clampf(local.x, -half.x, half.x), clampf(local.y, -half.y, half.y))
		var diff: Vector2 = local - clamped
		var r: float = float(ob["radius"])
		if diff.length() < r:
			var push_local: Vector2
			var pen: float
			if diff.length() > 0.0001:
				pen = r - diff.length()
				push_local = -diff.normalized() * pen
			else:
				# Centre inside the body: push out the short way.
				var px: float = half.x - absf(local.x)
				var py: float = half.y - absf(local.y)
				if px < py:
					pen = px + r
					push_local = Vector2(-signf(local.x) * pen, 0)
				else:
					pen = py + r
					push_local = Vector2(0, -signf(local.y) * pen)
			if pen > best_pen:
				best_pen = pen
				best_push = (axes[0] as Vector2) * push_local.x + (axes[1] as Vector2) * push_local.y
				best_name = ob["name"]
	return {"hit": best_pen > 0.0, "name": best_name, "push": best_push, "penetration": best_pen, "centre": best_centre}

# ------------------------------------------------------------------ building

func add_road(name: String, points: Array, width: float, centre_line: bool = true) -> void:
	var pts: Array = []
	for p in points:
		pts.append(p)
	roads.append({"name": name, "points": pts, "width": width, "centre_line": centre_line})

func _draw_road(road: Dictionary) -> void:
	var pts: Array = road["points"]
	var width: float = road["width"]
	_road_draw_index += 1
	var top_y: float = 0.02 + float(_road_draw_index) * 0.0008
	if road["name"] == "坂道（南周回）":
		# Slope segment: subdivided sloped boxes following the profile.
		var x: float = -130.0
		while x < -30.0:
			var x2: float = minf(x + 2.0, -30.0)
			var h1: float = elevation_at(Vector2(x, SLOPE_Z))
			var h2: float = elevation_at(Vector2(x2, SLOPE_Z))
			var len: float = sqrt((x2 - x) * (x2 - x) + (h2 - h1) * (h2 - h1)) + 0.05
			box(Vector3((x + x2) * 0.5, (h1 + h2) * 0.5 - 0.02, SLOPE_Z),
				Vector3(len, 0.04, width), road_material,
				Vector3(0, 0, atan2(h2 - h1, x2 - x)))
			x = x2
		return
	for i in range(pts.size() - 1):
		ground_strip(pts[i], pts[i + 1], width, top_y, road_material, width * 0.7)

func _draw_centre_dashes(road: Dictionary) -> void:
	if not road["centre_line"]:
		return
	var pts: Array = road["points"]
	var white := unshaded(Color(0.92, 0.92, 0.9))
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg_len: float = a.distance_to(b)
		var dir: Vector2 = (b - a) / maxf(seg_len, 0.001)
		var s: float = 4.0
		while s + 3.0 < seg_len - 3.0:
			var p0: Vector2 = a + dir * s
			var p1: Vector2 = a + dir * (s + 3.0)
			var y: float = 0.045 + elevation_at((p0 + p1) * 0.5)
			ground_strip(p0, p1, 0.15, y, white)
			s += 9.0

func _draw_edge_lines(points: Array, offset: float) -> void:
	var white := unshaded(Color(0.92, 0.92, 0.9))
	for side in [-1.0, 1.0]:
		for i in range(points.size() - 1):
			var a: Vector2 = points[i]
			var b: Vector2 = points[i + 1]
			# Trim at interior joints: square inner corners would protrude
			# into the corridor at bends (real kerbs mitre the corner).
			var dir0: Vector2 = (b - a).normalized()
			if i > 0:
				a += dir0 * offset * 1.4
			if i < points.size() - 2:
				b -= dir0 * offset * 1.4
			var d: Vector2 = (b - a).normalized()
			var n: Vector2 = Vector2(-d.y, d.x) * offset * side
			ground_strip(a + n, b + n, 0.12, 0.045, white)

func _kerb_along(points: Array, offset: float, name: String) -> void:
	# Low kerb walls along both edges (S-curve / crank): visible + collidable,
	# so touching the edge is detectable like a real course kerb/pole line.
	var kerb_mat := mat(Color(0.42, 0.42, 0.4))
	for side in [-1.0, 1.0]:
		for i in range(points.size() - 1):
			var a: Vector2 = points[i]
			var b: Vector2 = points[i + 1]
			# Trim at interior joints: square inner corners would protrude
			# into the corridor at bends (real kerbs mitre the corner).
			var dir0: Vector2 = (b - a).normalized()
			if i > 0:
				a += dir0 * offset * 1.4
			if i < points.size() - 2:
				b -= dir0 * offset * 1.4
			var d: Vector2 = (b - a)
			var seg_len: float = d.length()
			if seg_len < 0.1:
				continue
			var n: Vector2 = Vector2(-d.y, d.x).normalized() * offset * side
			var mid: Vector2 = (a + b) * 0.5 + n
			var yaw: float = atan2(-d.y, d.x)
			box(Vector3(mid.x, 0.075, mid.y), Vector3(seg_len + 0.1, 0.15, 0.24), kerb_mat,
				Vector3(0, yaw, 0))
			# OBB angle in heading convention: forward along segment direction.
			var heading: float = atan2(-d.x, -d.y)
			add_obstacle_obb(mid, Vector2(0.12, seg_len * 0.5 + 0.05), heading, name)

func _corner_fillet(corner: Vector2, dir_a: Vector2, dir_b: Vector2,
		radius: float, name: String) -> void:
	# すみ切り: real school/town corners are rounded (school standard:
	# corner-cut radius >= 5 m), not square points. Kerb arc of the given
	# radius tangent to both edges, with matching collision segments, so
	# the inner rear wheel tracks a smooth arc instead of a protruding
	# square corner. dir_a/dir_b point from the corner along each edge
	# into the non-road quadrant.
	var centre: Vector2 = corner + (dir_a + dir_b) * radius
	var kerb_mat := mat(Color(0.42, 0.42, 0.4))
	var white := unshaded(Color(0.92, 0.92, 0.9))
	var segs: int = 7
	var prev: Vector2 = corner + dir_a * radius
	for i in range(1, segs + 1):
		var t: float = float(i) / float(segs)
		var ang_a: float = atan2(-dir_a.y, -dir_a.x)
		var ang_b: float = atan2(-dir_b.y, -dir_b.x)
		var ang: float = lerpf(ang_a, ang_b, t)
		if absf(ang_b - ang_a) > PI:
			ang = ang_a + wrapf(ang_b - ang_a, -PI, PI) * t
		var p: Vector2 = centre + Vector2(cos(ang), sin(ang)) * radius
		var d: Vector2 = p - prev
		var seg_len: float = d.length()
		if seg_len > 0.05:
			var mid: Vector2 = (prev + p) * 0.5
			var yaw: float = atan2(-d.y, d.x)
			box(Vector3(mid.x, 0.075, mid.y), Vector3(seg_len + 0.08, 0.15, 0.24),
				kerb_mat, Vector3(0, yaw, 0))
			ground_strip(prev, p, 0.12, 0.045, white)
			var heading: float = atan2(-d.x, -d.y)
			add_obstacle_obb(mid, Vector2(0.12, seg_len * 0.5 + 0.04), heading, name)
		prev = p

func _pole(pos: Vector2, height: float, name: String, radius: float = 0.07) -> void:
	cylinder(Vector3(pos.x, height * 0.5, pos.y), radius, height, mat(Color(0.35, 0.37, 0.4), 0.5))
	add_obstacle_circle(pos, radius + 0.05, name)

func _cone(pos: Vector2) -> void:
	cylinder(Vector3(pos.x, 0.35, pos.y), 0.18, 0.7, mat(Color(0.95, 0.4, 0.08)),
		Vector3.ZERO, 0.03)
	cylinder(Vector3(pos.x, 0.38, pos.y), 0.115, 0.14, unshaded(Color.WHITE),
		Vector3.ZERO, 0.09)
	box(Vector3(pos.x, 0.02, pos.y), Vector3(0.38, 0.04, 0.38), mat(Color(0.95, 0.4, 0.08)))
	add_obstacle_circle(pos, 0.2, "コーン")

func _triangle_mesh(size: float, material: Material) -> MeshInstance3D:
	# Flat inverted triangle (Japanese 止まれ sign shape), double-sided.
	var verts := PackedVector3Array([
		Vector3(-size * 0.5, size * 0.42, 0), Vector3(size * 0.5, size * 0.42, 0),
		Vector3(0, -size * 0.5, 0)])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1)])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := material.duplicate() as StandardMaterial3D
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi

## Japanese stop sign: red inverted triangle, white border, 止まれ.
## driver_heading = heading of approaching traffic; sign faces the driver.
func _stop_sign(pos: Vector2, driver_heading: float) -> void:
	_pole(pos, 2.4, "一時停止標識")
	var holder := Node3D.new()
	holder.position = Vector3(pos.x, 2.15, pos.y)
	holder.rotation.y = driver_heading + PI  # face back toward approaching driver
	add_child(holder)
	var border := _triangle_mesh(0.95, unshaded(Color.WHITE))
	holder.add_child(border)
	var face := _triangle_mesh(0.82, unshaded(Color(0.85, 0.05, 0.08)))
	face.position.z = -0.012
	holder.add_child(face)
	var label := Label3D.new()
	label.text = "止まれ"
	label.font_size = 96
	label.pixel_size = 0.0035
	label.modulate = Color.WHITE
	label.position = Vector3(0, 0.08, -0.03)
	label.rotation.y = PI  # readable from the approaching driver's side
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	holder.add_child(label)
	# Stop line across the approach lane.
	var fwd := Vector2(-sin(driver_heading), -cos(driver_heading))
	var left := Vector2(fwd.y, -fwd.x)
	var line_centre: Vector2 = pos + fwd * 1.2 - left * 1.6
	ground_strip(line_centre - left * 1.6, line_centre + left * 1.6, 0.45, 0.05,
		unshaded(Color.WHITE))

func _signal_intersection(centre: Vector2, offset: float, road_half: float) -> void:
	# Four approaches; Japanese horizontal 3-lamp heads on the far-left corner,
	# pedestrian lamp on the same pole, crosswalks + stop lines.
	var approaches: Array = [
		{"heading": 0.0, "axis": "NS"},          # travelling north
		{"heading": PI, "axis": "NS"},           # travelling south
		{"heading": -PI / 2.0, "axis": "EW"},    # travelling east
		{"heading": PI / 2.0, "axis": "EW"},     # travelling west
	]
	var white := unshaded(Color(0.94, 0.94, 0.92))
	for ap in approaches:
		var h: float = ap["heading"]
		var fwd := Vector2(-sin(h), -cos(h))
		var left := Vector2(fwd.y, -fwd.x)
		var pole_pos: Vector2 = centre + fwd * (road_half + 2.6) + left * (road_half + 1.6)
		_pole(pole_pos, 4.6, "信号柱", 0.09)
		var head_centre: Vector3 = Vector3(pole_pos.x, 4.35, pole_pos.y) \
			- Vector3(fwd.x, 0, fwd.y) * 0.4
		var holder := Node3D.new()
		holder.position = head_centre
		holder.rotation.y = h + PI
		add_child(holder)
		var housing := MeshInstance3D.new()
		var hmesh := BoxMesh.new()
		hmesh.size = Vector3(1.15, 0.42, 0.28)
		hmesh.material = mat(Color(0.16, 0.17, 0.18), 0.6)
		housing.mesh = hmesh
		holder.add_child(housing)
		# Red-yellow-green left to right from the driver's seat.
		var lamp_defs: Array = [
			["red", 0.36, Color(1.0, 0.1, 0.1), Color(0.3, 0.05, 0.05)],
			["yellow", 0.0, Color(1.0, 0.75, 0.1), Color(0.3, 0.24, 0.04)],
			["green", -0.36, Color(0.1, 0.9, 0.35), Color(0.04, 0.26, 0.1)],
		]
		for ld in lamp_defs:
			var lamp := MeshInstance3D.new()
			var smesh := SphereMesh.new()
			smesh.radius = 0.145
			smesh.height = 0.29
			lamp.mesh = smesh
			lamp.position = Vector3(ld[1], 0, -0.16)
			holder.add_child(lamp)
			signal_lamps.append({"mesh": lamp, "axis": ap["axis"], "colour": ld[0],
				"offset": offset, "on_colour": ld[2], "off_colour": ld[3]})
		# Pedestrian signal (simple red/green pair) lower on the pole.
		var ped := MeshInstance3D.new()
		var pmesh := BoxMesh.new()
		pmesh.size = Vector3(0.34, 0.62, 0.2)
		pmesh.material = mat(Color(0.16, 0.17, 0.18), 0.6)
		ped.mesh = pmesh
		ped.position = Vector3(0, -1.7, -0.1)
		holder.add_child(ped)
		for pd in [["red", 0.15, Color(1.0, 0.15, 0.15), Color(0.3, 0.05, 0.05)],
				["green", -0.15, Color(0.15, 0.95, 0.4), Color(0.04, 0.26, 0.1)]]:
			var plamp := MeshInstance3D.new()
			var psmesh := SphereMesh.new()
			psmesh.radius = 0.09
			psmesh.height = 0.18
			plamp.mesh = psmesh
			plamp.position = Vector3(0, -1.7 + pd[1], -0.22)
			holder.add_child(plamp)
			# Pedestrians cross parallel to this approach's traffic axis.
			signal_lamps.append({"mesh": plamp, "axis": ap["axis"], "colour": pd[0],
				"offset": offset, "on_colour": pd[2], "off_colour": pd[3]})
		# Crosswalk stripes + stop line on this approach.
		var cw_centre: Vector2 = centre - fwd * (road_half + 1.7)
		for s in range(-3, 4):
			var stripe_c: Vector2 = cw_centre + left * float(s) * 0.95
			ground_strip(stripe_c - fwd * 1.1, stripe_c + fwd * 1.1, 0.5, 0.05, white)
		var stop_c: Vector2 = centre - fwd * (road_half + 3.6) + left * (road_half * 0.5)
		ground_strip(stop_c - left * road_half * 0.5, stop_c + left * road_half * 0.5,
			0.45, 0.05, white)

func _building(centre: Vector2, size: Vector2, height: float, colour: Color, name: String) -> void:
	box(Vector3(centre.x, height * 0.5, centre.y), Vector3(size.x, height, size.y), mat(colour))
	box(Vector3(centre.x, height + 0.15, centre.y), Vector3(size.x + 0.4, 0.3, size.y + 0.4),
		mat(Color(0.25, 0.26, 0.28)))
	var win := mat(Color(0.16, 0.22, 0.3), 0.3)
	var floors: int = int(height / 3.0)
	for f in range(floors):
		var wy: float = 1.8 + float(f) * 3.0
		box(Vector3(centre.x, wy, centre.y + size.y * 0.5 + 0.03),
			Vector3(size.x * 0.82, 1.1, 0.06), win)
		box(Vector3(centre.x, wy, centre.y - size.y * 0.5 - 0.03),
			Vector3(size.x * 0.82, 1.1, 0.06), win)
	add_obstacle_obb(centre, size * 0.5, 0.0, name)

func _tree(pos: Vector2) -> void:
	cylinder(Vector3(pos.x, 1.1, pos.y), 0.14, 2.2, mat(Color(0.36, 0.26, 0.18)))
	sphere(Vector3(pos.x, 2.9, pos.y), 1.25, mat(Color(0.18, 0.36, 0.2)))
	add_obstacle_circle(pos, 0.25, "樹木")

func _s_curve_points() -> Array:
	# S-curve: two r=7.5 m arcs (left then right), 3.5 m wide, between the
	# west loop (z=44 approach) and the vertical arterial (z=29 exit).
	# Arc1: centre (-112,36.5), start (-112,44) heading east, end (-104.5,36.5) heading north.
	var c1 := Vector2(-112, 36.5)
	var pts: Array = [Vector2(-130, 44), Vector2(-112, 44)]
	for i in range(1, 7):
		var t: float = float(i) / 6.0 * PI / 2.0
		pts.append(c1 + Vector2(sin(t), cos(t)) * 7.5)
	var c2 := Vector2(-97, 36.5)
	for i in range(1, 7):
		var t: float = float(i) / 6.0 * PI / 2.0
		pts.append(c2 + Vector2(-cos(t), -sin(t)) * 7.5)
	pts.append(Vector2(-80, 29))
	return pts

func build() -> void:
	road_material = mat(Color(0.32, 0.35, 0.38))
	# Ground: grass everywhere, concrete apron inside the school loop,
	# pavement base under the town.
	box(Vector3(15, -0.09, 0), Vector3(470, 0.1, 260), mat(Color(0.3, 0.42, 0.28)))
	box(Vector3(-80, -0.055, 0), Vector3(108, 0.05, 148), mat(Color(0.36, 0.37, 0.34)))
	box(Vector3(80, -0.055, 0), Vector3(190, 0.05, 118), mat(Color(0.33, 0.34, 0.31)))

	# ---- road network data (centreline + width) ----
	add_road("周回コース（北）", [Vector2(-130, -70), Vector2(-30, -70)], 8.0)
	add_road("周回コース（東）", [Vector2(-30, -70), Vector2(-30, 70)], 8.0)
	add_road("坂道（南周回）", [Vector2(-30, 70), Vector2(-130, 70)], 8.0)
	add_road("周回コース（西）", [Vector2(-130, 70), Vector2(-130, -70)], 8.0)
	add_road("幹線コース（縦）", [Vector2(-80, -70), Vector2(-80, 70)], 7.0)
	add_road("幹線コース（横）", [Vector2(-130, 0), Vector2(-30, 0)], 7.0)
	add_road("接続道路", [Vector2(-30, 0), Vector2(110, 0)], 6.0)
	add_road("クランク", [Vector2(-112, -70), Vector2(-112, -50),
		Vector2(-100, -50), Vector2(-100, 0)], 3.5, false)
	add_road("S字", _s_curve_points(), 3.5, false)
	add_road("方向変換の手前の道", [Vector2(-80, -35), Vector2(-30, -35)], 3.5, false)
	add_road("縦列駐車の道", [Vector2(-80, 38), Vector2(-30, 38)], 5.0, false)
	add_road("街の幹線（縦）", [Vector2(70, -50), Vector2(70, 50)], 6.0)
	add_road("街の北の道", [Vector2(10, -50), Vector2(110, -50)], 6.0)
	add_road("街の南の道", [Vector2(10, 50), Vector2(110, 50)], 6.0)
	add_road("街の東の道", [Vector2(110, -50), Vector2(110, 50)], 6.0)
	add_road("狭い生活道路", [Vector2(10, -50), Vector2(10, 50)], 4.0, false)
	add_road("駐車場入口", [Vector2(90, 0), Vector2(90, 16)], 6.0, false)
	# ---- new town district (east): shopping + residential blocks ----
	# Widths per 道路構造令: 6.0 m = 3.0 m lanes x2 (4th-class urban),
	# 5.5 m residential (2.75 m lanes, no centre line in reality -> dashes
	# omitted), 4.0 m narrow (3rd-class 5th-grade carriageway).
	add_road("街の北の道（東）", [Vector2(110, -50), Vector2(160, -50)], 6.0)
	add_road("街の南の道（東）", [Vector2(110, 50), Vector2(160, 50)], 6.0)
	add_road("東端通り", [Vector2(160, -50), Vector2(160, 50)], 6.0)
	add_road("商店街", [Vector2(110, -18), Vector2(160, -18)], 5.5, false)
	add_road("住宅街通り", [Vector2(110, 14), Vector2(160, 14)], 5.5, false)
	add_road("住宅街の縦通り", [Vector2(135, -50), Vector2(135, 50)], 5.5, false)
	add_road("狭い路地（横）", [Vector2(135, 32), Vector2(160, 32)], 4.0, false)
	add_road("狭い路地（縦）", [Vector2(147.5, 14), Vector2(147.5, 50)], 4.0, false)

	for road in roads:
		_draw_road(road)
	for road in roads:
		_draw_centre_dashes(road)

	# Edge lines + kerbs for the narrow course elements.
	var crank_pts: Array = [Vector2(-112, -70), Vector2(-112, -50),
		Vector2(-100, -50), Vector2(-100, 0)]
	_draw_edge_lines(crank_pts, 1.68)
	# Kerbs stop short of the junctions so entry/exit mouths stay open.
	_kerb_along([Vector2(-112, -53.5), Vector2(-112, -50), Vector2(-100, -50),
		Vector2(-100, -4.5)], 1.87, "クランクの縁石")
	var s_pts: Array = _s_curve_points()
	_draw_edge_lines(s_pts, 1.68)
	var s_kerb_pts: Array = s_pts.duplicate()
	s_kerb_pts[0] = Vector2(-125, 44)
	s_kerb_pts[s_kerb_pts.size() - 1] = Vector2(-84.5, 29)
	_kerb_along(s_kerb_pts, 1.87, "S字の縁石")
	_draw_edge_lines([Vector2(10, -50), Vector2(10, 50)], 1.93)

	# すみ切り corner fillets (school standard radius >= 5 m). Loop inner
	# corners, signal intersections, town corners; crank bend inner kerbs.
	_corner_fillet(Vector2(-126, -66), Vector2(1, 0), Vector2(0, 1), 5.0, "周回のすみ切り")
	_corner_fillet(Vector2(-34, -66), Vector2(-1, 0), Vector2(0, 1), 5.0, "周回のすみ切り")
	_corner_fillet(Vector2(-34, 66), Vector2(-1, 0), Vector2(0, -1), 5.0, "周回のすみ切り")
	_corner_fillet(Vector2(-126, 66), Vector2(1, 0), Vector2(0, -1), 5.0, "周回のすみ切り")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_corner_fillet(Vector2(-80 + sx * 3.5, sz * 3.5),
				Vector2(sx, 0), Vector2(0, sz), 5.0, "信号①のすみ切り")
			_corner_fillet(Vector2(70 + sx * 3.0, sz * 3.0),
				Vector2(sx, 0), Vector2(0, sz), 3.5, "信号②のすみ切り")
	_corner_fillet(Vector2(-110.13, -48.13), Vector2(1, 0), Vector2(0, 1), 1.87, "クランクの縁石")
	_corner_fillet(Vector2(-101.87, -51.87), Vector2(-1, 0), Vector2(0, -1), 1.87, "クランクの縁石")

	# ---- graph (connectivity self-test; lane-network seed for M3) ----
	var node_defs: Dictionary = {
		"loop_nw": Vector2(-130, -70), "loop_ne": Vector2(-30, -70),
		"loop_se": Vector2(-30, 70), "loop_sw": Vector2(-130, 70),
		"signal1": Vector2(-80, 0), "art_n": Vector2(-80, -70),
		"art_s": Vector2(-80, 70), "art_w": Vector2(-130, 0),
		"art_e": Vector2(-30, 0), "crank_in": Vector2(-112, -70),
		"crank_mid": Vector2(-100, -50), "crank_out": Vector2(-100, 0),
		"s_in": Vector2(-130, 44), "s_out": Vector2(-80, 29),
		"dirconv_w": Vector2(-80, -35), "dirconv_e": Vector2(-30, -35),
		"dirconv_bay_n": Vector2(-58, -39.25), "dirconv_bay_s": Vector2(-44, -30.75),
		"parallel_w": Vector2(-80, 38), "parallel_e": Vector2(-30, 38),
		"parallel_bay": Vector2(-58.25, 41.6),
		"crossing": Vector2(-80, CROSSING_Z), "slope_top": Vector2(-100, 70),
		"signal2": Vector2(70, 0), "narrow_n": Vector2(10, -50),
		"narrow_mid": Vector2(10, 0), "narrow_s": Vector2(10, 50),
		"town_ne": Vector2(110, -50), "town_se": Vector2(110, 50),
		"town_n_mid": Vector2(70, -50), "town_s_mid": Vector2(70, 50),
		"parking_in": Vector2(90, 0), "parking_lot": Vector2(90, 26),
		"shop_w": Vector2(110, -18), "shop_mid": Vector2(135, -18),
		"shop_e": Vector2(160, -18), "res_w": Vector2(110, 14),
		"res_mid": Vector2(135, 14), "res_e": Vector2(160, 14),
		"east_ne": Vector2(160, -50), "east_se": Vector2(160, 50),
		"vert_n": Vector2(135, -50), "vert_s": Vector2(135, 50),
		"alley_w": Vector2(135, 32), "alley_mid": Vector2(147.5, 32),
		"alley_e": Vector2(160, 32), "alley_n": Vector2(147.5, 14),
		"alley_s": Vector2(147.5, 50),
	}
	graph_nodes = node_defs
	graph_edges = [
		["loop_nw", "crank_in"], ["crank_in", "loop_ne"], ["loop_ne", "loop_se"],
		["loop_se", "art_s"], ["art_s", "slope_top"], ["slope_top", "loop_sw"],
		["loop_sw", "s_in"], ["s_in", "loop_nw"], ["loop_sw", "art_w"],
		["art_w", "crank_out"], ["crank_out", "signal1"], ["signal1", "art_e"],
		["art_e", "loop_ne"], ["art_e", "loop_se"], ["art_n", "loop_nw"],
		["art_n", "loop_ne"], ["art_n", "dirconv_w"], ["dirconv_w", "signal1"],
		["signal1", "s_out"], ["s_out", "parallel_w"], ["parallel_w", "crossing"],
		["crossing", "art_s"], ["crank_in", "crank_mid"], ["crank_mid", "crank_out"],
		["s_in", "s_out"], ["dirconv_w", "dirconv_bay_n"], ["dirconv_bay_n", "dirconv_e"],
		["dirconv_w", "dirconv_bay_s"], ["dirconv_bay_s", "dirconv_e"],
		["dirconv_e", "loop_ne"], ["parallel_w", "parallel_bay"],
		["parallel_bay", "parallel_e"], ["parallel_e", "loop_se"],
		["art_e", "narrow_mid"], ["narrow_mid", "signal2"], ["signal2", "parking_in"],
		["parking_in", "town_se"], ["narrow_n", "narrow_mid"], ["narrow_mid", "narrow_s"],
		["narrow_n", "town_n_mid"], ["town_n_mid", "town_ne"], ["town_ne", "town_se"],
		["town_se", "town_s_mid"], ["town_s_mid", "narrow_s"],
		["town_n_mid", "signal2"], ["signal2", "town_s_mid"],
		["parking_in", "parking_lot"],
		["town_ne", "vert_n"], ["vert_n", "east_ne"], ["east_ne", "shop_e"],
		["shop_e", "res_e"], ["res_e", "alley_e"], ["alley_e", "east_se"],
		["east_se", "alley_s"], ["alley_s", "vert_s"], ["vert_s", "town_s_mid"],
		["town_ne", "shop_w"], ["shop_w", "res_w"], ["res_w", "town_se"],
		["shop_w", "shop_mid"], ["shop_mid", "shop_e"],
		["res_w", "res_mid"], ["res_mid", "alley_n"], ["alley_n", "res_e"],
		["vert_n", "shop_mid"], ["shop_mid", "res_mid"], ["res_mid", "alley_w"],
		["alley_w", "vert_s"], ["alley_w", "alley_mid"], ["alley_mid", "alley_e"],
		["alley_n", "alley_mid"], ["alley_mid", "alley_s"],
	]

	# ---- signals ----
	_signal_intersection(Vector2(-80, 0), 0.0, 3.5)
	_signal_intersection(Vector2(70, 0), 8.0, 3.0)
	# Hedge on the SE corner of signal 1: poor-visibility corner.
	box(Vector3(-71, 0.6, 7.5), Vector3(8, 1.2, 6), mat(Color(0.2, 0.4, 0.22)))
	add_obstacle_obb(Vector2(-71, 7.5), Vector2(4, 3), 0.0, "生け垣")

	# ---- stop signs on the narrow road (both ends + arterial crossing) ----
	_stop_sign(Vector2(7.4, -44), 0.0)          # northbound, north end
	_stop_sign(Vector2(12.6, 44), PI)           # southbound, south end
	_stop_sign(Vector2(7.4, -6.5), 0.0)         # northbound at arterial
	_stop_sign(Vector2(12.6, 6.5), PI)          # southbound at arterial

	# ---- direction-change bays (3.5 wide x 5 deep) + kerb walls + poles ----
	var white := unshaded(Color(0.94, 0.94, 0.92))
	for bay in [Rect2(-59.75, -41.75, 3.5, 5.0), Rect2(-45.75, -33.25, 3.5, 5.0)]:
		box(Vector3(bay.position.x + 1.75, 0.015, bay.position.y + 2.5),
			Vector3(3.5, 0.03, 5.0), road_material)
		# Outline (three sides; the road side stays open).
		ground_strip(Vector2(bay.position.x, bay.position.y),
			Vector2(bay.position.x, bay.position.y + 5.0), 0.12, 0.05, white)
		ground_strip(Vector2(bay.position.x + 3.5, bay.position.y),
			Vector2(bay.position.x + 3.5, bay.position.y + 5.0), 0.12, 0.05, white)
		var back_y: float = bay.position.y if bay.position.y < -35.0 else bay.position.y + 5.0
		ground_strip(Vector2(bay.position.x, back_y),
			Vector2(bay.position.x + 3.5, back_y), 0.12, 0.05, white)
		# Kerb walls on the three closed sides.
		var kerb_mat := mat(Color(0.42, 0.42, 0.4))
		for side_x in [bay.position.x - 0.12, bay.position.x + 3.62]:
			box(Vector3(side_x, 0.09, bay.position.y + 2.5), Vector3(0.24, 0.18, 5.2), kerb_mat)
			add_obstacle_obb(Vector2(side_x, bay.position.y + 2.5), Vector2(0.12, 2.6), 0.0,
				"方向変換の縁石")
		box(Vector3(bay.position.x + 1.75, 0.09, back_y + (0.12 if back_y < -35.0 else -0.12) * -1.0),
			Vector3(3.9, 0.18, 0.24), kerb_mat)
		add_obstacle_obb(Vector2(bay.position.x + 1.75,
			back_y + (0.12 if back_y < -35.0 else -0.12) * -1.0),
			Vector2(1.95, 0.12), 0.0, "方向変換の縁石")
		# Entrance poles.
		var mouth_y: float = bay.position.y + 5.0 if bay.position.y < -35.0 else bay.position.y
		_pole(Vector2(bay.position.x, mouth_y), 0.9, "方向変換ポール", 0.05)
		_pole(Vector2(bay.position.x + 3.5, mouth_y), 0.9, "方向変換ポール", 0.05)

	# ---- parallel-parking bay 2.2 x 7.5 with end poles ----
	box(Vector3(-58.25, 0.015, 41.6), Vector3(7.5, 0.03, 2.2), road_material)
	ground_strip(Vector2(-62, 42.7), Vector2(-54.5, 42.7), 0.12, 0.05, white)
	ground_strip(Vector2(-62, 40.5), Vector2(-62, 42.7), 0.12, 0.05, white)
	ground_strip(Vector2(-54.5, 40.5), Vector2(-54.5, 42.7), 0.12, 0.05, white)
	_pole(Vector2(-62, 41.6), 0.9, "縦列駐車ポール", 0.05)
	_pole(Vector2(-54.5, 41.6), 0.9, "縦列駐車ポール", 0.05)

	# ---- level crossing （踏切） on the vertical arterial ----
	_build_crossing()

	# ---- town buildings ----
	_building(Vector2(40, -25), Vector2(30, 24), 12.0, Color(0.55, 0.48, 0.4), "建物")
	_building(Vector2(40, 25), Vector2(30, 24), 9.0, Color(0.42, 0.5, 0.58), "建物")
	_building(Vector2(91, -25), Vector2(28, 24), 15.0, Color(0.5, 0.44, 0.38), "建物")
	_building(Vector2(-8, -25), Vector2(24, 24), 8.0, Color(0.48, 0.52, 0.46), "建物")
	_building(Vector2(-8, 25), Vector2(24, 24), 10.0, Color(0.56, 0.5, 0.42), "建物")
	_building(Vector2(40, 68), Vector2(36, 16), 7.0, Color(0.5, 0.46, 0.4), "建物")

	# ---- parking lot: 2.5 x 5.0 bays both sides, 6 m aisle ----
	box(Vector3(90, 0.01, 26.5), Vector3(16, 0.04, 25), road_material)
	for i in range(10):
		var z: float = 14.0 + float(i) * 2.5
		ground_strip(Vector2(82, z), Vector2(87, z), 0.12, 0.05, white)
		ground_strip(Vector2(93, z), Vector2(98, z), 0.12, 0.05, white)
	ground_strip(Vector2(87, 14), Vector2(87, 39), 0.12, 0.05, white)
	ground_strip(Vector2(93, 14), Vector2(93, 39), 0.12, 0.05, white)
	# Wheel stops + a few parked-car blocks (scale reference, collidable).
	for i in range(9):
		var zc: float = 15.25 + float(i) * 2.5
		box(Vector3(82.6, 0.08, zc), Vector3(0.18, 0.16, 1.6), mat(Color(0.6, 0.6, 0.58)))
		box(Vector3(97.4, 0.08, zc), Vector3(0.18, 0.16, 1.6), mat(Color(0.6, 0.6, 0.58)))
	for spec in [[84.5, 17.75, Color(0.7, 0.25, 0.2)], [84.5, 25.25, Color(0.25, 0.35, 0.7)],
			[95.5, 30.25, Color(0.75, 0.75, 0.78)], [95.5, 35.25, Color(0.2, 0.5, 0.3)]]:
		box(Vector3(spec[0], 0.52, spec[1]), Vector3(4.3, 0.85, 1.75), mat(spec[2], 0.4))
		box(Vector3(spec[0] - 0.2, 1.18, spec[1]), Vector3(2.1, 0.5, 1.6), mat(Color(0.15, 0.2, 0.28), 0.3))
		add_obstacle_obb(Vector2(spec[0], spec[1]), Vector2(2.15, 0.875), 0.0, "駐車車両")
	# P sign at the entrance.
	_pole(Vector2(86.5, 3.0), 2.6, "駐車場標識")
	var p_label := Label3D.new()
	p_label.text = "P"
	p_label.font_size = 160
	p_label.pixel_size = 0.005
	p_label.modulate = Color(0.15, 0.35, 0.95)
	p_label.position = Vector3(86.5, 2.5, 3.0)
	p_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(p_label)

	# Fences along the narrow road (houses set close to the street).
	var fence_mat := mat(Color(0.4, 0.34, 0.28))
	for spec in [[6.7, -28.0, 36.0], [13.3, -28.0, 36.0], [6.7, 28.0, 36.0], [13.3, 28.0, 36.0]]:
		box(Vector3(spec[0], 0.5, spec[1]), Vector3(0.18, 1.0, spec[2]), fence_mat)
		add_obstacle_obb(Vector2(spec[0], spec[1]), Vector2(0.09, spec[2] * 0.5), 0.0, "狭路の塀")

	# ---- width gate (training element, not a school standard) on east loop ----
	_cone(Vector2(-31.1, -20))
	_cone(Vector2(-28.9, -20))
	_cone(Vector2(86.8, 12))
	_cone(Vector2(93.2, 12))

	# ---- trees / lamps for scale ----
	for p in [Vector2(-122, -58), Vector2(-40, -58), Vector2(-122, 58),
			Vector2(-45, 58), Vector2(20, -58), Vector2(60, 58), Vector2(102, -58)]:
		_tree(p)
	for p in [Vector2(0, -4.5), Vector2(40, 4.5), Vector2(80, -4.5)]:
		_pole(p, 5.0, "街灯", 0.08)
		sphere(Vector3(p.x, 5.1, p.y), 0.22, unshaded(Color(1.0, 0.95, 0.8)))

	_build_new_town()

	# ---- boundary hedge so the car cannot leave the world ----
	var hedge_mat := mat(Color(0.16, 0.32, 0.18))
	for spec in [[Vector2(15, -80), Vector2(165, 0.6)], [Vector2(15, 80), Vector2(165, 0.6)],
			[Vector2(-140, 0), Vector2(0.6, 80)], [Vector2(172, 0), Vector2(0.6, 80)]]:
		var c: Vector2 = spec[0]
		var half: Vector2 = spec[1]
		box(Vector3(c.x, 0.6, c.y), Vector3(half.x * 2.0, 1.2, half.y * 2.0), hedge_mat)
		add_obstacle_obb(c, half, 0.0, "外周の生け垣")

# ------------------------------------------------------------------ new town

## Speed-limit sign: white disc, red ring, number (規制標識 最高速度, 60 cm).
func _speed_sign(pos: Vector2, driver_heading: float, kmh: int) -> void:
	_pole(pos, 2.4, "速度標識")
	var holder := Node3D.new()
	holder.position = Vector3(pos.x, 2.1, pos.y)
	holder.rotation.y = driver_heading + PI
	add_child(holder)
	var disc := MeshInstance3D.new()
	var cmesh := CylinderMesh.new()
	cmesh.top_radius = 0.3
	cmesh.bottom_radius = 0.3
	cmesh.height = 0.04
	cmesh.radial_segments = 32
	cmesh.material = unshaded(Color(0.85, 0.05, 0.08))
	disc.mesh = cmesh
	disc.rotation.x = PI / 2.0
	holder.add_child(disc)
	var inner := MeshInstance3D.new()
	var imesh := CylinderMesh.new()
	imesh.top_radius = 0.23
	imesh.bottom_radius = 0.23
	imesh.height = 0.05
	imesh.radial_segments = 32
	imesh.material = unshaded(Color.WHITE)
	inner.mesh = imesh
	inner.rotation.x = PI / 2.0
	holder.add_child(inner)
	var label := Label3D.new()
	label.text = str(kmh)
	label.font_size = 128
	label.pixel_size = 0.0028
	label.modulate = Color(0.08, 0.08, 0.1)
	label.position = Vector3(0, 0, -0.05)
	label.rotation.y = PI
	holder.add_child(label)

## Crosswalk across a road: centre, road heading, carriageway width.
func _crosswalk(centre: Vector2, road_heading: float, width: float) -> void:
	var white := unshaded(Color(0.94, 0.94, 0.92))
	var fwd := Vector2(-sin(road_heading), -cos(road_heading))
	var left := Vector2(fwd.y, -fwd.x)
	var n: int = int(width / 0.95)
	for s in range(-n, n + 1):
		var c: Vector2 = centre + left * float(s) * 0.95
		ground_strip(c - fwd * 1.1, c + fwd * 1.1, 0.5, 0.05, white)

## Utility pole （電柱） with crossarm; collidable.
func _utility_pole(pos: Vector2) -> void:
	cylinder(Vector3(pos.x, 4.5, pos.y), 0.16, 9.0, mat(Color(0.42, 0.4, 0.38)), Vector3.ZERO, 0.12)
	box(Vector3(pos.x, 8.3, pos.y), Vector3(1.8, 0.12, 0.12), mat(Color(0.35, 0.33, 0.3)))
	box(Vector3(pos.x, 7.6, pos.y), Vector3(1.4, 0.1, 0.1), mat(Color(0.35, 0.33, 0.3)))
	add_obstacle_circle(pos, 0.22, "電柱")

func _street_light(pos: Vector2, arm_dir: Vector2) -> void:
	_pole(pos, 5.5, "街灯", 0.08)
	var tip: Vector2 = pos + arm_dir * 1.6
	ground_strip(pos, tip, 0.1, 5.5, mat(Color(0.35, 0.37, 0.4), 0.5))
	sphere(Vector3(tip.x, 5.45, tip.y), 0.2, unshaded(Color(1.0, 0.95, 0.8)))
	# M4: real light source, off by day (main.gd sets energy by time of day).
	var omni := OmniLight3D.new()
	omni.position = Vector3(tip.x, 5.3, tip.y)
	omni.light_color = Color(1.0, 0.88, 0.66)
	omni.light_energy = 0.0
	omni.omni_range = 20.0
	omni.shadow_enabled = false
	add_child(omni)
	street_lamp_lights.append(omni)

func set_street_lamps(energy: float) -> void:
	for omni in street_lamp_lights:
		(omni as OmniLight3D).light_energy = energy

## Parked car block on street (scale reference, collidable). heading = car heading.
func _parked_car(pos: Vector2, heading: float, colour: Color) -> void:
	var holder := Node3D.new()
	holder.position = Vector3(pos.x, 0, pos.y)
	holder.rotation.y = heading
	add_child(holder)
	var body := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(1.75, 0.85, 4.3)
	bmesh.material = mat(colour, 0.4)
	body.mesh = bmesh
	body.position.y = 0.52
	holder.add_child(body)
	var cabin := MeshInstance3D.new()
	var cmesh := BoxMesh.new()
	cmesh.size = Vector3(1.6, 0.5, 2.1)
	cmesh.material = mat(Color(0.15, 0.2, 0.28), 0.3)
	cabin.mesh = cmesh
	cabin.position = Vector3(0, 1.18, 0.2)
	holder.add_child(cabin)
	add_obstacle_obb(pos, Vector2(0.875, 2.15), heading, "路上駐車車両")

## Shop unit facing the shopping street. side: -1 north side (front faces
## south/+z), +1 south side. Front wall on the sidewalk back edge.
func _shop(centre_x: float, front_z: float, side: float, colour: Color, sign: String) -> void:
	var depth: float = 9.0
	var cz: float = front_z + side * depth * 0.5
	box(Vector3(centre_x, 2.6, cz), Vector3(9.6, 5.2, depth), mat(colour))
	box(Vector3(centre_x, 5.35, cz), Vector3(10.0, 0.3, depth + 0.4), mat(Color(0.25, 0.26, 0.28)))
	# Storefront glass + awning + sign board.
	box(Vector3(centre_x, 1.3, front_z - side * 0.06), Vector3(8.4, 2.6, 0.12),
		mat(Color(0.2, 0.32, 0.42), 0.25))
	var awn := box(Vector3(centre_x, 2.85, front_z - side * 0.85), Vector3(9.0, 0.08, 1.8),
		mat(Color(0.75, 0.3, 0.25)), Vector3(side * 0.35, 0, 0))
	awn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	box(Vector3(centre_x, 3.9, front_z - side * 0.1), Vector3(9.0, 1.0, 0.18),
		unshaded(Color(0.96, 0.93, 0.85)))
	var label := Label3D.new()
	label.text = sign
	label.font_size = 128
	label.pixel_size = 0.004
	label.modulate = Color(0.15, 0.15, 0.2)
	label.position = Vector3(centre_x, 3.9, front_z - side * 0.24)
	if side > 0.0:
		label.rotation.y = PI
	add_child(label)
	add_obstacle_obb(Vector2(centre_x, cz), Vector2(4.8, depth * 0.5), 0.0, "商店")

## Detached house with pitched roof, front wall/hedge and gate gap.
## facing: +1 front faces +z (south), -1 faces -z.
func _house(centre: Vector2, facing: float, colour: Color, hedge: bool) -> void:
	box(Vector3(centre.x, 2.4, centre.y), Vector3(8.0, 4.8, 7.0), mat(colour))
	# Pitched roof: two slabs.
	for s in [-1.0, 1.0]:
		box(Vector3(centre.x, 5.55, centre.y + s * 1.85), Vector3(8.7, 0.14, 4.3),
			mat(Color(0.3, 0.28, 0.3)), Vector3(s * 0.62, 0, 0))
	var win := mat(Color(0.16, 0.22, 0.3), 0.3)
	box(Vector3(centre.x - 2.0, 1.6, centre.y + facing * 3.53), Vector3(2.2, 1.4, 0.06), win)
	box(Vector3(centre.x + 2.2, 1.5, centre.y + facing * 3.53), Vector3(1.1, 2.1, 0.06),
		mat(Color(0.35, 0.25, 0.18)))
	add_obstacle_obb(centre, Vector2(4.0, 3.5), 0.0, "住宅")
	# Front boundary: block wall or hedge with a gate gap at x+2.2.
	var bz: float = centre.y + facing * 5.2
	var bmat: Material = mat(Color(0.2, 0.4, 0.22)) if hedge else mat(Color(0.55, 0.53, 0.5))
	var bh: float = 1.1 if hedge else 1.3
	for seg in [[centre.x - 1.9, 4.2], [centre.x + 3.5, 1.0]]:
		box(Vector3(seg[0], bh * 0.5, bz), Vector3(seg[1], bh, 0.35), bmat)
		add_obstacle_obb(Vector2(seg[0], bz), Vector2(seg[1] * 0.5, 0.18), 0.0,
			"生け垣" if hedge else "ブロック塀")

func _build_new_town() -> void:
	var white := unshaded(Color(0.94, 0.94, 0.92))
	var walk_mat := mat(Color(0.52, 0.52, 0.5))
	# Sidewalks 2.0 m (道路構造令 art.11: >=2 m) along shopping street and
	# the 6 m streets of the new district; raised kerb edge lines.
	for spec in [[Vector2(110, -21.75), Vector2(160, -21.75)],
			[Vector2(110, -14.25), Vector2(160, -14.25)],
			[Vector2(110, -54.0), Vector2(160, -54.0)],
			[Vector2(164.0, -50), Vector2(164.0, 50)]]:
		ground_strip(spec[0], spec[1], 2.0, 0.09, walk_mat)
	# Edge lines （車道外側線） on 5.5/4 m streets (no centre line: these are
	# 生活道路， statutory 30 km/h since 2026-09 where no centre line).
	_draw_edge_lines([Vector2(110, -18), Vector2(160, -18)], 2.68)
	_draw_edge_lines([Vector2(110, 14), Vector2(160, 14)], 2.68)
	_draw_edge_lines([Vector2(135, -50), Vector2(135, 50)], 2.68)
	_draw_edge_lines([Vector2(135, 32), Vector2(160, 32)], 1.93)
	_draw_edge_lines([Vector2(147.5, 14), Vector2(147.5, 50)], 1.93)
	# Green belt （グリーンベルト） along the narrow alley: visual narrowing.
	var green := mat(Color(0.25, 0.55, 0.3))
	ground_strip(Vector2(135, 30.25), Vector2(157, 30.25), 0.5, 0.04, green)
	ground_strip(Vector2(135, 33.75), Vector2(157, 33.75), 0.5, 0.04, green)

	# No kerb fillets at the new 5.5 m intersections: a 3.5 m fillet arc
	# protrudes into the turning swept path on narrow streets (drive-test
	# contacts); real すみ切り here is just the rounded pavement corner.
	# Shopping street: storefronts both sides, signs, parked cars.
	var signs_n: Array = ["パン屋", "薬局", "本屋", "八百屋"]
	var signs_s: Array = ["喫茶店", "花屋", "理髪店", "コンビニ"]
	var shop_cols: Array = [Color(0.62, 0.55, 0.45), Color(0.5, 0.58, 0.62),
		Color(0.66, 0.6, 0.5), Color(0.55, 0.5, 0.58)]
	# Shop centres keep clear of the x=110/135/160 crossings.
	var shop_xs: Array = [119.3, 128.9, 144.05, 153.65]
	for i in range(4):
		_shop(shop_xs[i], -22.75, -1.0, shop_cols[i], signs_n[i])
		_shop(shop_xs[i], -13.25, 1.0, shop_cols[(i + 2) % 4], signs_s[i])
	# Parked cars along the south kerb of the shopping street (leaves the
	# north lane + part of south lane: passing practice) and residential.
	_parked_car(Vector2(121, -15.6), -PI / 2.0, Color(0.7, 0.25, 0.2))
	_parked_car(Vector2(144, -15.6), -PI / 2.0, Color(0.25, 0.35, 0.7))
	_parked_car(Vector2(152, -20.4), PI / 2.0, Color(0.75, 0.75, 0.78))
	_parked_car(Vector2(116, 16.6), -PI / 2.0, Color(0.2, 0.5, 0.3))
	_parked_car(Vector2(132.6, 28), 0.0, Color(0.85, 0.6, 0.15))

	# Residential houses: along 住宅街通り south side and 縦通り east side.
	var house_cols: Array = [Color(0.72, 0.66, 0.58), Color(0.6, 0.64, 0.68),
		Color(0.7, 0.6, 0.52), Color(0.64, 0.62, 0.56)]
	var house_xs_s: Array = [118.0, 124.0, 141.0, 153.0]
	for i in range(4):
		_house(Vector2(house_xs_s[i], 22.5), -1.0, house_cols[i], i % 2 == 0)
	var house_xs_n: Array = [118.0, 127.0, 142.0]
	for i in range(3):
		_house(Vector2(house_xs_n[i], 4.5), 1.0, house_cols[(i + 1) % 4], i % 2 == 1)
	_house(Vector2(152.0, -40.0), -1.0, house_cols[0], false)
	# Apartment block NW of the new district.
	_building(Vector2(122, -38), Vector2(18, 14), 12.0, Color(0.52, 0.5, 0.46), "マンション")
	_building(Vector2(122, 42), Vector2(16, 12), 9.0, Color(0.48, 0.54, 0.58), "建物")

	# Crosswalks at shopping/residential crossings and T-junctions.
	_crosswalk(Vector2(131, -18), -PI / 2.0, 5.5)
	_crosswalk(Vector2(139, -18), -PI / 2.0, 5.5)
	_crosswalk(Vector2(135, -12), 0.0, 5.5)
	_crosswalk(Vector2(131, 14), -PI / 2.0, 5.5)
	_crosswalk(Vector2(135, 8), 0.0, 5.5)
	_crosswalk(Vector2(156, -18), -PI / 2.0, 5.5)
	_crosswalk(Vector2(147.5, 20), 0.0, 4.0)
	# Stop signs: minor-road approaches at T/cross junctions.
	_stop_sign(Vector2(131.6, -11.5), 0.0)      # northbound 縦通り at 商店街
	_stop_sign(Vector2(138.4, -24.5), PI)       # southbound
	_stop_sign(Vector2(131.6, 20.5), 0.0)       # northbound at 住宅街通り
	_stop_sign(Vector2(144.8, 17.5), 0.0)       # northbound alley at 住宅街通り
	_stop_sign(Vector2(138.5, 29.5), -PI / 2.0) # eastbound alley
	# Speed signs: 40 on 6 m streets, 30 in the residential/shopping area.
	_speed_sign(Vector2(114, -46.5), -PI / 2.0, 40)
	_speed_sign(Vector2(163.5, -30), PI, 40)
	_speed_sign(Vector2(114, -13.8), -PI / 2.0, 30)
	_speed_sign(Vector2(113, 17.8), -PI / 2.0, 30)
	_speed_sign(Vector2(138.2, -44), PI, 30)

	# Utility poles along streets (Japanese streetscape) + street lights.
	for x in [114.0, 126.0, 140.0, 152.0]:
		_utility_pole(Vector2(x, -12.6))
		_utility_pole(Vector2(x + 6.0, 10.6))
	for z in [-42.0, -30.0, 2.0, 24.0, 42.0]:
		_utility_pole(Vector2(138.1, z))
	for spec in [[Vector2(120, -23.2), Vector2(0, 1)], [Vector2(145, -12.8), Vector2(0, -1)],
			[Vector2(120, 10.8), Vector2(0, 1)], [Vector2(150, 17.2), Vector2(0, -1)],
			[Vector2(163.2, -18), Vector2(-1, 0)], [Vector2(163.2, 20), Vector2(-1, 0)]]:
		_street_light(spec[0], spec[1])
	for p in [Vector2(144, -14.25),
			Vector2(114, 18.5), Vector2(140, 29)]:
		_tree(p)


func _build_crossing() -> void:
	# Rails across the vertical arterial at z = CROSSING_Z, 1.1 m gauge,
	# sleepers, crossbuck signs, flashing lamps, raised barrier arms.
	var steel := mat(Color(0.55, 0.57, 0.6), 0.35)
	var sleeper := mat(Color(0.3, 0.24, 0.18))
	for dz in [-0.55, 0.55]:
		box(Vector3(-80, 0.07, CROSSING_Z + dz), Vector3(20, 0.08, 0.09), steel)
	for i in range(25):
		var x: float = -89.6 + float(i) * 0.8
		box(Vector3(x, 0.035, CROSSING_Z), Vector3(0.28, 0.05, 2.0), sleeper)
	# Crossing deck over the road width.
	box(Vector3(-80, 0.045, CROSSING_Z), Vector3(7.4, 0.05, 2.6), mat(Color(0.4, 0.36, 0.3)))
	# Stop lines both approaches.
	var white := unshaded(Color(0.94, 0.94, 0.92))
	ground_strip(Vector2(-83.5, CROSSING_Z + 3.6), Vector2(-80, CROSSING_Z + 3.6), 0.45, 0.06, white)
	ground_strip(Vector2(-80, CROSSING_Z - 3.6), Vector2(-76.5, CROSSING_Z - 3.6), 0.45, 0.06, white)
	for spec in [[Vector2(-84.6, CROSSING_Z + 2.2), 0.0], [Vector2(-75.4, CROSSING_Z - 2.2), PI]]:
		var pos: Vector2 = spec[0]
		var driver_heading: float = spec[1]
		_pole(pos, 3.4, "踏切警報機", 0.08)
		var holder := Node3D.new()
		holder.position = Vector3(pos.x, 3.1, pos.y)
		holder.rotation.y = driver_heading + PI
		add_child(holder)
		# Crossbuck (X) — 踏切警標.
		for ang in [deg_to_rad(35.0), deg_to_rad(-35.0)]:
			var bar := MeshInstance3D.new()
			var bmesh := BoxMesh.new()
			bmesh.size = Vector3(1.15, 0.18, 0.04)
			bmesh.material = unshaded(Color(0.95, 0.8, 0.1))
			bar.mesh = bmesh
			bar.rotation.z = ang
			holder.add_child(bar)
		# Flashing lamp pair.
		for i in range(2):
			var lamp := MeshInstance3D.new()
			var smesh := SphereMesh.new()
			smesh.radius = 0.13
			smesh.height = 0.26
			lamp.mesh = smesh
			lamp.position = Vector3(-0.28 + float(i) * 0.56, -0.55, -0.12)
			holder.add_child(lamp)
			crossing_lamps.append({"mesh": lamp, "phase": i})
		# Barrier arm (遮断桿, yellow/black stripes), animated in M3:
		# pivot at the pole, arm reaches across the approach lane when
		# lowered. dir +1 extends east, -1 extends west.
		var dir: float = 1.0 if pos.x < -80.0 else -1.0
		var pivot := Node3D.new()
		pivot.position = Vector3(pos.x, 1.15, pos.y)
		add_child(pivot)
		for seg in range(6):
			var arm := MeshInstance3D.new()
			var amesh := BoxMesh.new()
			amesh.size = Vector3(0.62, 0.14, 0.06)
			amesh.material = unshaded(Color(0.95, 0.8, 0.1) if seg % 2 == 0 else Color(0.08, 0.08, 0.08))
			arm.mesh = amesh
			arm.position = Vector3(dir * (0.35 + float(seg) * 0.62), 0, 0)
			pivot.add_child(arm)
		pivot.rotation.z = dir * deg_to_rad(80.0)
		crossing_arms.append({"pivot": pivot, "dir": dir})
