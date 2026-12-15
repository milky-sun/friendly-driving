class_name VehicleModel
extends RefCounted
## Vehicle dynamics model: dynamic bicycle model with tire friction limits,
## blended to exact kinematics at parking speed so inner-wheel difference and
## low-speed manoeuvring stay geometrically correct.
##
## Conventions: position = rear-axle centre (Godot XZ, forward = -Z at heading 0),
## heading + = left, speed = signed forward speed of the CG, steering + = left.
## Lateral velocity vy is CG velocity to the car's left; yaw_rate + = left.
## Formulas/parameters are documented in docs/physics.md and mirrored in
## verification/ (Rust + Python). Parameters live in the shared car JSON.

const GEARS: Array[String] = ["P", "R", "N", "D"]
const G: float = 9.80665

var data: Dictionary
var wheelbase: float
var position: Vector3 = Vector3.ZERO
var heading: float = 0.0
var speed: float = 0.0
var lateral_velocity: float = 0.0
var yaw_rate: float = 0.0
var steering_angle: float = 0.0
var steering_velocity: float = 0.0  # rad/s, road-wheel equivalent
var gear_index: int = 0  # P
var throttle_pedal: float = 0.0
var brake_pedal: float = 0.0
var brake_pressure: float = 0.0  # lagged brake force demand (0..1 of system cap)
var engine_force_frac: float = 0.0  # lagged engine force demand
var parking_brake: bool = false
var last_shift_message: String = ""
var surface_mu: float = 0.85
var surface_wet: bool = false  # wet surfaces lose more mu with speed
var brake_temp_c: float = 80.0  # lumped brake temperature (fade model)
var brake_assist_active: bool = false
var slope_grade: float = 0.0  # rise per metre along forward, + = uphill (set by map each step)
var last_longitudinal_accel: float = 0.0
var last_lateral_accel: float = 0.0
var last_front_load_n: float = 0.0
var last_rear_load_n: float = 0.0

func _init(car_data: Dictionary) -> void:
	data = car_data
	wheelbase = float(data["dimensions_m"]["wheelbase_m"])
	surface_mu = float(data["dynamics"]["mu_dry_asphalt"])

func gear() -> String:
	return GEARS[gear_index]

func cg_from_rear_axle() -> float:
	# Front weight fraction = CG distance from rear axle / wheelbase.
	return wheelbase * float(data["dynamics"]["front_weight_fraction"])

func cg_to_front_axle() -> float:
	return wheelbase - cg_from_rear_axle()

func max_steering_at_speed() -> float:
	# Mechanical lock only. Speed sensitivity comes from aligning torque and
	# tire saturation, not from artificially shrinking the available angle.
	return deg_to_rad(float(data["steering"]["max_road_wheel_angle_deg"]))

func steering_wheel_angle_deg() -> float:
	return rad_to_deg(steering_angle) * float(data["steering"]["steering_ratio"])

## Ackermann angles for the two front wheels. Returns [left, right] in rad.
## Inner wheel steers more; at full lock this is a large, visible difference.
func ackermann_angles() -> Array:
	var delta: float = steering_angle
	if absf(delta) < 0.0001:
		return [0.0, 0.0]
	var track: float = float(data["dimensions_m"]["track_front_m"])
	var frac: float = float(data["steering"]["ackermann_fraction"])
	var radius: float = wheelbase / tan(absf(delta))  # to rear-axle centre
	var inner: float = atan(wheelbase / maxf(radius - track * 0.5, 0.1))
	var outer: float = atan(wheelbase / (radius + track * 0.5))
	inner = lerpf(absf(delta), inner, frac)
	outer = lerpf(absf(delta), outer, frac)
	if delta > 0.0:  # turning left: left wheel is inner
		return [inner, outer]
	return [-outer, -inner]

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

func _steering_step(delta: float, steer_input: float) -> void:
	# Steering as a damped second-order system (road-wheel equivalent):
	#   I * delta'' = driver torque - aligning torque - damping - friction
	# Keyboard input commands driver torque, never the angle directly, so the
	# wheel has weight and lag and returns smoothly without snapping.
	var st: Dictionary = data["steering"]
	var inertia: float = float(st["inertia_kg_m2_road_wheel_equiv"])
	var damping: float = float(st["damping_nm_s_per_rad"])
	var friction: float = float(st["friction_torque_nm"])
	# Power steering: aligning stiffness must stay low at parking speed so the
	# driver can actually reach full lock while creeping (with /3.0 the wheel
	# saturated near 18 deg at 4 km/h and crank bends were impossible).
	var speed_factor: float = absf(speed) / (absf(speed) + 8.0)
	var mu_factor: float = surface_mu / float(data["dynamics"]["mu_dry_asphalt"])
	var k_align: float = lerpf(float(st["aligning_stiffness_low_speed_nm_per_rad"]),
		float(st["aligning_stiffness_high_speed_nm_per_rad"]) * mu_factor, speed_factor)
	var driver_torque: float = clampf(steer_input, -1.0, 1.0) \
		* float(st["driver_torque_max_nm_road_wheel_equiv"])
	var torque: float = driver_torque - k_align * steering_angle \
		- damping * steering_velocity \
		- friction * tanh(steering_velocity / 0.02)
	steering_velocity += torque / inertia * delta
	steering_angle += steering_velocity * delta
	var limit: float = max_steering_at_speed()
	if steering_angle > limit:
		steering_angle = limit
		steering_velocity = minf(steering_velocity, 0.0)
	elif steering_angle < -limit:
		steering_angle = -limit
		steering_velocity = maxf(steering_velocity, 0.0)

func _pedal_step(pedal: float, target: float, delta: float, bite: float,
		rate_initial: float, rate_deep: float, rate_release: float) -> float:
	if target > pedal:
		var rate: float = rate_initial if pedal < bite else rate_deep
		return minf(target, pedal + rate * delta)
	return maxf(target, pedal - rate_release * delta)

func step(delta: float, throttle_input: float, brake_input: float, steer_input: float) -> void:
	var pt: Dictionary = data["powertrain_at"]
	var dyn: Dictionary = data["dynamics"]
	var mass: float = float(dyn["mass_kg"])
	var a: float = cg_to_front_axle()   # CG to front axle
	var b: float = cg_from_rear_axle()  # CG to rear axle
	var h: float = float(dyn["cg_height_m"])

	# Pedal travel, two regimes (research in docs/physics.md). A real foot:
	# normal application ramps pedal force ~100-200 N/s (UN R13-H test
	# procedure) and everyday stops use ~80-150 N for 0.2-0.4 g, so full
	# travel takes ~0.5-0.7 s; an emergency stomp reaches ~500 N in
	# 0.15-0.25 s (NCAP protocol) and brake assist (BAS, R13-H Annex 9:
	# category B/C detect fast pedal application) then drives pressure to
	# ABS cycling. A binary key cannot express pedal speed, so plain S is
	# the normal progressive press and Shift+S (brake_input 2.0) is the
	# stomp that triggers BAS. JNCAP's FCWS setup (4.0 m/s2 reached in
	# 0.2 s, pedal rate capped 400 mm/s) sits between the two: a firm,
	# deliberate press, faster than normal, slower than panic.
	throttle_pedal = _pedal_step(throttle_pedal, clampf(throttle_input, 0.0, 1.0), delta,
		float(pt["throttle_pedal_bite_point"]), float(pt["throttle_pedal_rate_initial_per_s"]),
		float(pt["throttle_pedal_rate_deep_per_s"]), float(pt["throttle_release_rate_per_s"]))
	var panic: bool = brake_input > 1.5
	if panic:
		brake_assist_active = true
	elif brake_input < 0.5:
		brake_assist_active = false
	if brake_input > 0.5:
		# Two-stage travel: initial bite to 45% at 2.2/s, then deep travel
		# at 1.4/s (full in ~0.6 s). Panic: 6/s (full in ~0.17 s).
		brake_pedal = _pedal_step(brake_pedal, 1.0, delta,
			float(pt["brake_pedal_bite_point"]),
			float(pt["brake_pedal_rate_panic_per_s"]) if panic else float(pt["brake_pedal_rate_initial_per_s"]),
			float(pt["brake_pedal_rate_panic_per_s"]) if panic else float(pt["brake_pedal_rate_deep_per_s"]),
			float(pt["brake_pedal_release_rate_per_s"]))
	else:
		brake_pedal = move_toward(brake_pedal, 0.0,
			delta * float(pt["brake_pedal_release_rate_per_s"]))
	# Pressure demand = pedal^1.6 (booster jump-in/knee shape: shallow
	# travel gentle, deep travel strong). BAS raises demand toward full
	# once the stomp is detected, as R13-H requires (max achievable rate
	# or full ABS cycling). Hydraulic/tire force lag tau 0.06 s limits jerk.
	var brake_demand: float = pow(brake_pedal, float(pt["brake_pedal_curve_exponent"]))
	if brake_assist_active and brake_pedal > 0.25:
		brake_demand = maxf(brake_demand, float(pt["brake_assist_demand"]))
	# BAS pressure still has to build in the hydraulics: longer effective
	# lag in panic so decel reaches ~6 m/s2 around 0.3 s, not instantly.
	var pressure_tau: float = float(pt["brake_pressure_lag_tau_s"]) * (2.0 if brake_assist_active else 1.0)
	brake_pressure += (brake_demand - brake_pressure) * (1.0 - exp(-delta / pressure_tau))
	engine_force_frac += (throttle_pedal - engine_force_frac) \
		* (1.0 - exp(-delta / float(pt["engine_force_lag_tau_s"])))
	_steering_step(delta, steer_input)

	# Axle loads with longitudinal load transfer from the previous step.
	var weight: float = mass * G
	var fz_front: float = weight * b / wheelbase - mass * last_longitudinal_accel * h / wheelbase
	var fz_rear: float = weight * a / wheelbase + mass * last_longitudinal_accel * h / wheelbase
	fz_front = clampf(fz_front, weight * 0.05, weight * 0.95)
	fz_rear = clampf(fz_rear, weight * 0.05, weight * 0.95)
	last_front_load_n = fz_front
	last_rear_load_n = fz_rear
	var load_exp: float = float(dyn["tire_load_sensitivity_exponent"])
	# Tire mu falls with speed: weakly on dry asphalt, more on wet (water
	# film / drainage). Literature direction is consistent; magnitudes here
	# are class estimates (docs/physics.md): at 60 km/h dry -1.3%, wet -5%;
	# at 100 km/h dry -3%, wet -11% relative to the low-speed table value.
	var mu_speed_factor: float = clampf(1.0 - (0.006 if surface_wet else 0.0015) \
		* maxf(absf(speed) - 8.0, 0.0), 0.8, 1.0)
	var mu_eff: float = surface_mu * mu_speed_factor
	var mu_front: float = mu_eff * pow(fz_front / (weight * b / wheelbase), -load_exp)
	var mu_rear: float = mu_eff * pow(fz_rear / (weight * a / wheelbase), -load_exp)

	# Lateral tire forces (dynamic bicycle). Only meaningful rolling forward;
	# reverse and parking use the kinematic blend below.
	var fy_front: float = 0.0
	var fy_rear: float = 0.0
	if speed > 0.5:
		var alpha_front: float = steering_angle - atan2(lateral_velocity + a * yaw_rate, speed)
		var alpha_rear: float = -atan2(lateral_velocity - b * yaw_rate, speed)
		fy_front = clampf(float(dyn["cornering_stiffness_front_n_per_rad"]) * alpha_front,
			-mu_front * fz_front, mu_front * fz_front)
		fy_rear = clampf(float(dyn["cornering_stiffness_rear_n_per_rad"]) * alpha_rear,
			-mu_rear * fz_rear, mu_rear * fz_rear)
	var fy_total: float = fy_front + fy_rear

	# Longitudinal force request.
	var fx: float = 0.0
	match gear():
		"P":
			fx = -signf(speed) * minf(absf(speed) / maxf(delta, 0.001), float(pt["max_brake_decel_m_s2"])) * mass if absf(speed) > 0.001 else 0.0
		"D", "R":
			var dir: float = 1.0 if gear() == "D" else -1.0
			var creep: float = dir * (float(pt["creep_speed_drive_m_s"]) if dir > 0.0 else float(pt["creep_speed_reverse_m_s"]))
			if engine_force_frac > 0.01 and brake_pedal < 0.05:
				var taper: float = clampf(1.0 - absf(speed) / float(pt["max_speed_m_s"]), 0.15, 1.0)
				var engine_fx: float = dir * float(pt["max_accel_m_s2"]) * engine_force_frac * taper * mass
				# Front-wheel drive traction limit.
				engine_fx = clampf(engine_fx, -mu_front * fz_front, mu_front * fz_front)
				fx += engine_fx
			elif brake_pedal < 0.05:
				if absf(speed) < absf(creep) or signf(speed) != dir:
					# Creep torque eases the car toward creep speed.
					fx += clampf((creep - speed) / maxf(delta, 0.001), -float(pt["creep_accel_m_s2"]), float(pt["creep_accel_m_s2"])) * mass
				else:
					# Above creep with no throttle: engine braking.
					fx += -dir * float(pt["engine_braking_decel_m_s2"]) * mass
		"N":
			pass
	# Brakes: system capability capped by the friction circle (ABS threshold).
	if brake_pressure > 0.005 or parking_brake:
		var pedal: float = maxf(brake_pressure, 1.0 if parking_brake else 0.0)
		# Low-speed taper: a real driver eases pressure as the car comes to
		# rest so deceleration fades instead of snapping to zero with a jerk.
		# Only for moderate pedal; a deep/emergency press keeps full force.
		if pedal < 0.85 and absf(speed) < 1.5:
			pedal *= lerpf(0.35, 1.0, clampf(absf(speed) / 1.5, 0.0, 1.0))
		var circle: float = sqrt(maxf(pow(mu_eff * weight, 2.0) - fy_total * fy_total, 0.0))
		# Thermal fade: lumped temperature, effectiveness 1.0 up to 250 C
		# falling to 0.75 at 450 C (pad fade range; estimates, physics.md).
		# One 40 km/h stop adds ~35 C, so practice driving stays cold;
		# repeated high-speed stops accumulate.
		var fade: float = clampf(1.0 - 0.25 * clampf((brake_temp_c - 250.0) / 200.0, 0.0, 1.0), 0.75, 1.0)
		var brake_fx: float = minf(float(pt["max_brake_decel_m_s2"]) * fade * pedal * mass, circle)
		brake_temp_c += brake_fx * absf(speed) * delta / float(pt["brake_thermal_capacity_j_per_k"])
		if absf(speed) > 0.001:
			fx += -signf(speed) * brake_fx
		# At standstill the static-hold branch below cancels slope/creep;
		# do not zero the whole force here or creep can never start.
	# Slope gravity: a = -g*sin(atan(grade)) along forward. On the school
	# slope (gentle 7% / steep 11%) this is 0.68 / 1.07 m/s2, so in N the car
	# rolls back, D creep (torque cap ~0.85 m/s2) holds the gentle slope but
	# not the steep one, and the parking brake holds both. Verified in
	# verification/ (slope_gravity_accel) and the self-test.
	var slope_fx: float = -mass * G * slope_grade / sqrt(1.0 + slope_grade * slope_grade)
	var holding: bool = brake_pedal > 0.5 or parking_brake or gear() == "P"
	if holding and absf(speed) < 0.05 and absf(slope_fx) < float(pt["max_brake_decel_m_s2"]) * mass:
		# Static hold: brake/parking/P cancels slope (and creep) at standstill.
		fx = 0.0
		speed = 0.0
	else:
		fx += slope_fx
	# Brake cooling toward ambient (slow; tau ~5 min).
	brake_temp_c += (30.0 - brake_temp_c) * (1.0 - exp(-delta / 300.0))
	# Rolling resistance + aerodynamic drag (never reverse the car alone).
	if absf(speed) > 0.01:
		var rr: float = float(dyn["rolling_resistance_coeff"]) * weight
		var aero: float = 0.5 * float(dyn["air_density_kg_m3"]) * float(dyn["drag_area_m2"]) * speed * absf(speed)
		fx += -signf(speed) * rr - aero
	# Friction circle for the total longitudinal force as well.
	var fx_limit: float = sqrt(maxf(pow(mu_eff * weight, 2.0) - fy_total * fy_total, 0.0))
	fx = clampf(fx, -fx_limit, fx_limit)

	var accel_x: float = fx / mass
	# Prevent brake/creep overshoot through zero in one step.
	if brake_pedal > 0.5 and throttle_pedal < 0.05 and absf(speed) < absf(accel_x) * delta:
		speed = 0.0
		accel_x = 0.0
	else:
		speed += (accel_x + lateral_velocity * yaw_rate) * delta
	speed = clampf(speed, -float(pt["max_reverse_speed_m_s"]), float(pt["max_speed_m_s"]))
	if absf(speed) < 0.005 and throttle_pedal < 0.01 and absf(slope_grade) < 0.01:
		speed = 0.0
	last_longitudinal_accel = accel_x

	# Yaw / lateral dynamics, blended to exact kinematics at parking speed.
	var yaw_kin: float = speed / wheelbase * tan(steering_angle)
	var vy_kin: float = b * yaw_kin  # rear axle has no lateral slip kinematically
	var blend: float = smoothstep(1.0, 3.0, speed)  # 0 = kinematic, 1 = dynamic
	if blend > 0.0 and speed > 0.5:
		var iz: float = float(dyn["yaw_inertia_kg_m2"])
		var yaw_accel: float = (a * fy_front - b * fy_rear) / iz
		var vy_accel: float = fy_total / mass - speed * yaw_rate
		var dyn_yaw: float = yaw_rate + yaw_accel * delta
		var dyn_vy: float = lateral_velocity + vy_accel * delta
		yaw_rate = lerpf(yaw_kin, dyn_yaw, blend)
		lateral_velocity = lerpf(vy_kin, dyn_vy, blend)
	else:
		yaw_rate = yaw_kin
		lateral_velocity = vy_kin
	last_lateral_accel = speed * yaw_rate

	# Integrate rear-axle position. Rear-axle lateral velocity = vy - b*yaw.
	var mid_heading: float = heading + yaw_rate * delta * 0.5
	var vy_rear: float = lateral_velocity - b * yaw_rate
	var dx: float = -sin(mid_heading) * speed - cos(mid_heading) * vy_rear
	var dz: float = -cos(mid_heading) * speed + sin(mid_heading) * vy_rear
	position += Vector3(dx, 0.0, dz) * delta
	heading += yaw_rate * delta

func reset() -> void:
	position = Vector3.ZERO
	heading = 0.0
	speed = 0.0
	lateral_velocity = 0.0
	yaw_rate = 0.0
	steering_angle = 0.0
	steering_velocity = 0.0
	gear_index = 0
	throttle_pedal = 0.0
	brake_pedal = 0.0
	brake_pressure = 0.0
	engine_force_frac = 0.0
	parking_brake = false
	last_shift_message = ""
	last_longitudinal_accel = 0.0
	last_lateral_accel = 0.0
	slope_grade = 0.0
	brake_temp_c = 80.0
	brake_assist_active = false
