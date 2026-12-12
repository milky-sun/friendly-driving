class_name VehicleModel
extends RefCounted
## Custom kinematic bicycle model. Not Godot vehicle physics.
## State: rear-axle centre position (Vector3, y unused), heading yaw (Godot Y rotation),
## signed speed along the car's forward axis, road-wheel steering angle (rad, + = left).
## The authoritative formulas are mirrored in verification/ (Rust + Python).

const GEARS: Array[String] = ["P", "R", "N", "D"]

var data: Dictionary
var wheelbase: float
var position: Vector3 = Vector3.ZERO
var heading: float = 0.0
var speed: float = 0.0
var steering_angle: float = 0.0
var gear_index: int = 0  # P
var throttle_pedal: float = 0.0
var brake_pedal: float = 0.0
var parking_brake: bool = false
var last_shift_message: String = ""

func _init(car_data: Dictionary) -> void:
	data = car_data
	wheelbase = float(data["dimensions_m"]["wheelbase_m"])

func gear() -> String:
	return GEARS[gear_index]

func max_steering_at_speed() -> float:
	var s: Dictionary = data["steering"]
	var limit: float = deg_to_rad(float(s["max_road_wheel_angle_deg"]))
	var ref: float = float(s["speed_limit_reference_m_s"])
	var ratio: float = absf(speed) / ref
	return limit / (1.0 + ratio * ratio)

func steering_wheel_angle_deg() -> float:
	# Positive = turned left, matching steering_angle sign.
	return rad_to_deg(steering_angle) * float(data["steering"]["steering_ratio"])

## Request a gear change. delta: +1 toward D, -1 toward P.
## Real AT manners: brake must be pressed; P/R/D engagement only near standstill.
func request_shift(delta: int) -> bool:
	var target: int = clampi(gear_index + delta, 0, GEARS.size() - 1)
	if target == gear_index:
		last_shift_message = ""
		return false
	if brake_pedal < 0.1:
		last_shift_message = "シフトにはブレーキが必要です"
		return false
	var involves_drive: bool = GEARS[target] != "N" and gear() != "N"
	if involves_drive and absf(speed) > 0.5:
		last_shift_message = "停車してからシフトしてください"
		return false
	if GEARS[target] == "P" and absf(speed) > 0.1:
		last_shift_message = "停車してからPに入れてください"
		return false
	gear_index = target
	last_shift_message = ""
	return true

## Advance one step. steer_input: -1 right .. +1 left (digital keys ramped by caller
## into pedal values; steering itself ramps here so the wheel cannot snap).
func step(delta: float, throttle_input: float, brake_input: float, steer_input: float) -> void:
	var pt: Dictionary = data["powertrain_at"]
	var st: Dictionary = data["steering"]

	# Pedals are continuous values that ramp while keys are held.
	throttle_pedal = move_toward(throttle_pedal, clampf(throttle_input, 0.0, 1.0), delta * 2.5)
	brake_pedal = move_toward(brake_pedal, clampf(brake_input, 0.0, 1.0), delta * 4.0)

	# Steering: turn at a limited rate, self-centre when released, clamp by speed.
	var limit: float = max_steering_at_speed()
	if absf(steer_input) > 0.01:
		steering_angle += signf(steer_input) * deg_to_rad(float(st["road_wheel_rate_deg_s"])) * delta
	else:
		var return_rate: float = deg_to_rad(float(st["return_rate_deg_s"])) * clampf(absf(speed) / 3.0, 0.15, 1.0)
		steering_angle = move_toward(steering_angle, 0.0, return_rate * delta)
	steering_angle = clampf(steering_angle, -limit, limit)

	# Longitudinal.
	var accel: float = 0.0
	match gear():
		"P":
			speed = move_toward(speed, 0.0, float(pt["max_brake_decel_m_s2"]) * delta)
		"D", "R":
			var dir: float = 1.0 if gear() == "D" else -1.0
			var creep: float = dir * (float(pt["creep_speed_drive_m_s"]) if dir > 0.0 else float(pt["creep_speed_reverse_m_s"]))
			if throttle_pedal > 0.01 and brake_pedal < 0.05:
				var taper: float = clampf(1.0 - absf(speed) / float(pt["max_speed_m_s"]), 0.15, 1.0)
				accel += dir * float(pt["max_accel_m_s2"]) * throttle_pedal * taper
			elif brake_pedal < 0.05:
				# Creep phenomenon: ease toward creep speed with no pedals.
				speed = move_toward(speed, creep, float(pt["creep_accel_m_s2"]) * delta)
		"N":
			pass
	if brake_pedal > 0.01:
		speed = move_toward(speed, 0.0, float(pt["max_brake_decel_m_s2"]) * brake_pedal * delta)
	if parking_brake:
		speed = move_toward(speed, 0.0, float(pt["max_brake_decel_m_s2"]) * delta)
	if accel != 0.0:
		speed += accel * delta
	# Drag + rolling resistance (never reverses the car by themselves).
	var drag: float = float(pt["drag_coeff"]) * speed * absf(speed)
	speed -= drag * delta
	if gear() == "N" and brake_pedal < 0.01:
		speed = move_toward(speed, 0.0, float(pt["rolling_resistance_m_s2"]) * delta)
	speed = clampf(speed, -float(pt["max_reverse_speed_m_s"]), float(pt["max_speed_m_s"]))

	# Bicycle kinematics, midpoint integration.
	var yaw_rate: float = speed / wheelbase * tan(steering_angle)
	var mid_heading: float = heading + yaw_rate * delta * 0.5
	var forward: Vector3 = Vector3(-sin(mid_heading), 0.0, -cos(mid_heading))
	position += forward * speed * delta
	heading += yaw_rate * delta

func reset() -> void:
	position = Vector3.ZERO
	heading = 0.0
	speed = 0.0
	steering_angle = 0.0
	gear_index = 0
	throttle_pedal = 0.0
	brake_pedal = 0.0
	parking_brake = false
	last_shift_message = ""
