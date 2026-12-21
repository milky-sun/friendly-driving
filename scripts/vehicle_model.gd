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
# Water depth on a wet surface (mm). The mu table's wet values are the
# reference depth (0.5 mm, a standard friction-test film); deeper water
# adds partial-hydroplaning lift, shallower (damp) slightly more grip.
# Set by the map/weather layer; default = reference, so wet behaviour is
# unchanged until something sets it.
var water_depth_mm: float = 0.5
# Lumped tire temperature. Starts warmed (a lesson car in use); set lower
# for a cold start. Factor is small at mild temperatures, larger below
# ~7 C where summer compounds stiffen (docs/physics.md).
var tire_temp_c: float = 40.0
var ambient_temp_c: float = 20.0
var abs_enabled: bool = true  # false = pre-ABS car: over-demand locks wheels
var abs_active: bool = false  # ABS cycling this step (for HUD/pedal feel)
var wheel_locked: bool = false  # locked this step: lateral force collapses
var last_slip_ratio: float = 0.0  # estimated longitudinal slip ratio 0..1
var last_mu_eff: float = 0.85  # peak mu after speed/water/temp factors
var _abs_phase_s: float = 0.0  # ABS cycle phase accumulator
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
	water_depth_mm = float(data["dynamics"]["water_depth_reference_mm"])
	tire_temp_c = float(data["dynamics"]["tire_temp_warm_c"])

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

## Normalized longitudinal mu vs slip ratio (1.0 at the peak).
## Peak at 10-20% slip (wet lower, ~12%); locked (slip 1) sliding mu is
## ~22% below peak dry and ~35% below wet in this calibration, inside the
## literature ranges (20-30% dry, up to ~50% wet; docs/physics.md).
## Rising branch is a saturating exponential (steep longitudinal stiffness,
## concave to the peak); falling branch decays to the sliding ratio.
func slip_mu_factor(slip: float) -> float:
	var dyn: Dictionary = data["dynamics"]
	var s_peak: float = float(dyn["slip_peak_ratio_wet" if surface_wet else "slip_peak_ratio_dry"])
	var sliding: float = float(dyn["sliding_mu_ratio_wet" if surface_wet else "sliding_mu_ratio_dry"])
	var s: float = clampf(slip, 0.0, 1.0)
	if s <= s_peak:
		var k: float = 18.0
		return (1.0 - exp(-k * s)) / (1.0 - exp(-k * s_peak))
	var decay: float = (1.0 - exp(-(s - s_peak) / 0.25)) / (1.0 - exp(-(1.0 - s_peak) / 0.25))
	return 1.0 - (1.0 - sliding) * decay

## Inverse of the rising branch: slip ratio at a demand/peak force ratio.
func _slip_for_demand(ratio: float) -> float:
	var dyn: Dictionary = data["dynamics"]
	var s_peak: float = float(dyn["slip_peak_ratio_wet" if surface_wet else "slip_peak_ratio_dry"])
	var k: float = 18.0
	var arg: float = clampf(ratio, 0.0, 1.0) * (1.0 - exp(-k * s_peak))
	return -log(maxf(1.0 - arg, 0.0001)) / k

## Tire-temperature mu factor: 0.88 at -5 C, 0.94 at 5 C, 0.985 at 20 C,
## 1.0 from warm (40 C) to 80 C, back to 0.94 at 120 C (overheated).
## Passenger tires operate ~40-60 C after 5-15 min; the mild-temperature
## effect is deliberately small because the evidence for a large one on
## all-season/summer tires above ~10 C is weak (docs/physics.md).
func tire_temp_mu_factor(temp_c: float) -> float:
	var pts: Array = [[-5.0, 0.88], [5.0, 0.94], [20.0, 0.985], [40.0, 1.0], [80.0, 1.0], [120.0, 0.94]]
	if temp_c <= pts[0][0]:
		return pts[0][1]
	for i in range(pts.size() - 1):
		if temp_c <= pts[i + 1][0]:
			var f: float = (temp_c - pts[i][0]) / (pts[i + 1][0] - pts[i][0])
			return lerpf(pts[i][1], pts[i + 1][1], f)
	return pts[pts.size() - 1][1]

## Horne/NASA dynamic-hydroplaning speed (deep water): V = 6.35*sqrt(p_kPa)
## km/h. At the assumed 230 kPa for 185/65R15 that is ~96 km/h. It needs
## water deeper than the tread can drain; partial lift starts well below.
func hydroplaning_speed_kmh() -> float:
	return 6.35 * sqrt(float(data["dynamics"]["tire_pressure_kpa"]))

## Peak mu after speed, water-depth and tire-temperature factors.
func _peak_mu() -> float:
	var dyn: Dictionary = data["dynamics"]
	# Tire mu falls with speed: weakly dry, more wet (water film/drainage).
	# At 60 km/h dry -1.3%, wet -5%; 100 km/h dry -3%, wet -11% vs table.
	var coeff: float = float(dyn["mu_speed_coeff_wet_per_m_s" if surface_wet else "mu_speed_coeff_dry_per_m_s"])
	var mu: float = surface_mu * clampf(1.0 - coeff \
		* maxf(absf(speed) - float(dyn["mu_speed_reference_m_s"]), 0.0), 0.8, 1.0)
	if surface_wet:
		var h_ref: float = float(dyn["water_depth_reference_mm"])
		if water_depth_mm > h_ref:
			# Partial hydroplaning: hydrodynamic lift share grows with
			# (v/v_horne)^2 and with depth beyond what tread drains.
			# Depth factor saturates ~3 mm (above tread groove capacity
			# for practical purposes); mu blends toward a film floor.
			var depth_factor: float = clampf((water_depth_mm - h_ref) / 2.5, 0.0, 1.0)
			var v_ratio: float = absf(speed) * 3.6 / hydroplaning_speed_kmh()
			var lift: float = clampf(v_ratio * v_ratio * depth_factor, 0.0, 0.92)
			mu = mu * (1.0 - lift) + float(dyn["hydroplaning_mu_floor"]) * lift
		elif water_depth_mm < h_ref:
			# Damp rather than wet: thin film, a little grip back.
			# Capped +12% at zero depth (still far below dry mu).
			mu *= 1.0 + 0.12 * (h_ref - water_depth_mm) / h_ref
	return mu * tire_temp_mu_factor(tire_temp_c)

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
	# Load sensitivity: peak force ~ Fz^0.85 (mu ~ Fz^-0.15), the middle of
	# the literature q=0.8-0.9 range for road tires. Load transfer therefore
	# costs total grip, front and rear alike -- including longitudinally,
	# via mu_long below (previously the brake circle ignored it).
	var load_exp: float = float(dyn["tire_load_sensitivity_exponent"])
	var mu_eff: float = _peak_mu()
	last_mu_eff = mu_eff
	var fz_front_static: float = weight * b / wheelbase
	var fz_rear_static: float = weight * a / wheelbase
	var mu_front: float = mu_eff * pow(fz_front / fz_front_static, -load_exp)
	var mu_rear: float = mu_eff * pow(fz_rear / fz_rear_static, -load_exp)
	# Load-weighted peak mu for the longitudinal friction circle.
	var mu_long: float = (mu_front * fz_front + mu_rear * fz_rear) / weight

	# Lateral tire forces (dynamic bicycle). Only meaningful rolling forward;
	# reverse and parking use the kinematic blend below.
	var fy_front: float = 0.0
	var fy_rear: float = 0.0
	if speed > 0.5:
		var alpha_front: float = steering_angle - atan2(lateral_velocity + a * yaw_rate, speed)
		var alpha_rear: float = -atan2(lateral_velocity - b * yaw_rate, speed)
		# Cornering stiffness also grows sublinearly with load (~Fz^0.8):
		# braking loads the front axle (stiffer) and unloads the rear.
		var c_exp: float = float(dyn["cornering_stiffness_load_exponent"])
		var c_front: float = float(dyn["cornering_stiffness_front_n_per_rad"]) \
			* pow(fz_front / fz_front_static, c_exp)
		var c_rear: float = float(dyn["cornering_stiffness_rear_n_per_rad"]) \
			* pow(fz_rear / fz_rear_static, c_exp)
		fy_front = clampf(c_front * alpha_front, -mu_front * fz_front, mu_front * fz_front)
		fy_rear = clampf(c_rear * alpha_rear, -mu_rear * fz_rear, mu_rear * fz_rear)
		if wheel_locked:
			# A locked tire slides along its velocity vector and makes
			# almost no lateral force: steering stops working. This is
			# the main thing ABS preserves, even where it does not
			# shorten the stop. (One-step lag from the brake branch.)
			fy_front *= 0.15
			fy_rear *= 0.15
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
	# Brakes: pedal demand vs the slip-ratio mu curve. Demand below the
	# peak tracks the rising branch (slip grows with demand). Demand above
	# the peak is where ABS earns its keep: it cycles pressure ~10 Hz
	# around the peak, holding a mean efficiency of 0.93 dry / 0.90 wet of
	# peak mu -- not the perfect 1.0 threshold this model used before, and
	# well above locked sliding mu (0.78 / 0.65 of peak). That ordering
	# matches measured ABS-vs-locked studies (mu +13% dry, +30% wet).
	# On dry asphalt the 7.5 m/s2 demand cap sits below peak mu*g, so ABS
	# rarely triggers there in this car; on wet/low-mu surfaces it does.
	# ABS cuts out at walking speed (real systems release below ~5 km/h),
	# blending to sliding mu for the final metre.
	abs_active = false
	wheel_locked = false
	if brake_pressure > 0.005 or parking_brake:
		var pedal: float = maxf(brake_pressure, 1.0 if parking_brake else 0.0)
		# Low-speed taper: a real driver eases pressure as the car comes to
		# rest so deceleration fades instead of snapping to zero with a jerk.
		# Only for moderate pedal; a deep/emergency press keeps full force.
		if pedal < 0.85 and absf(speed) < 1.5:
			pedal *= lerpf(0.35, 1.0, clampf(absf(speed) / 1.5, 0.0, 1.0))
		var circle: float = sqrt(maxf(pow(mu_long * weight, 2.0) - fy_total * fy_total, 0.0))
		# Thermal fade: lumped temperature, effectiveness 1.0 up to 250 C
		# falling to 0.75 at 450 C (pad fade range; estimates, physics.md).
		# One 40 km/h stop adds ~35 C, so practice driving stays cold;
		# repeated high-speed stops accumulate.
		var fade_min: float = float(pt["brake_fade_min_effectiveness"])
		var fade: float = clampf(1.0 - (1.0 - fade_min) * clampf(
			(brake_temp_c - float(pt["brake_fade_start_c"]))
			/ (float(pt["brake_fade_full_c"]) - float(pt["brake_fade_start_c"])), 0.0, 1.0),
			fade_min, 1.0)
		var demand_fx: float = float(pt["max_brake_decel_m_s2"]) * fade * pedal * mass
		var brake_fx: float
		if parking_brake or circle <= 0.0 or demand_fx <= circle:
			brake_fx = minf(demand_fx, circle)
			last_slip_ratio = _slip_for_demand(demand_fx / circle) if circle > 0.0 else 0.0
		else:
			var sliding: float = float(dyn["sliding_mu_ratio_wet" if surface_wet else "sliding_mu_ratio_dry"])
			if abs_enabled:
				var eff_mean: float = float(dyn["abs_efficiency_wet" if surface_wet else "abs_efficiency_dry"])
				_abs_phase_s += delta
				var cycle: float = sin(TAU * float(dyn["abs_cycle_frequency_hz"]) * _abs_phase_s)
				var eff: float = eff_mean + float(dyn["abs_cycle_amplitude"]) * cycle
				# Low-speed cutout: blend ABS efficiency to sliding mu.
				var cutout: float = smoothstep(float(dyn["abs_cutout_low_m_s"]),
					float(dyn["abs_cutout_high_m_s"]), absf(speed))
				eff = lerpf(sliding, eff, cutout)
				abs_active = cutout > 0.5
				brake_fx = circle * eff
				var s_peak: float = float(dyn["slip_peak_ratio_wet" if surface_wet else "slip_peak_ratio_dry"])
				last_slip_ratio = s_peak * (1.0 + 0.35 * cycle * cutout) \
					+ (1.0 - cutout) * (1.0 - s_peak)
			else:
				wheel_locked = absf(speed) > 0.5
				brake_fx = circle * sliding
				last_slip_ratio = 1.0 if wheel_locked else _slip_for_demand(1.0)
		brake_temp_c += brake_fx * absf(speed) * delta / float(pt["brake_thermal_capacity_j_per_k"])
		if absf(speed) > 0.001:
			fx += -signf(speed) * brake_fx
		# At standstill the static-hold branch below cancels slope/creep;
		# do not zero the whole force here or creep can never start.
	else:
		last_slip_ratio = 0.0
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
	# Tire warm-up: rolling flexing heats toward a speed-dependent
	# equilibrium (ambient + up to ~32 C at highway speed, i.e. the
	# 40-60 C operating range), tau ~4 min moving, ~20 min cooling parked.
	# 5-15 min to full grip from cold is the literature ballpark.
	var tire_eq: float = ambient_temp_c + clampf(absf(speed) * 1.1, 0.0, 32.0)
	var tire_tau: float = 240.0 if absf(speed) > 0.5 else 1200.0
	tire_temp_c += (tire_eq - tire_temp_c) * (1.0 - exp(-delta / tire_tau))
	# Rolling resistance + aerodynamic drag (never reverse the car alone).
	if absf(speed) > 0.01:
		var rr: float = float(dyn["rolling_resistance_coeff"]) * weight
		var aero: float = 0.5 * float(dyn["air_density_kg_m3"]) * float(dyn["drag_area_m2"]) * speed * absf(speed)
		fx += -signf(speed) * rr - aero
	# Friction circle for the total longitudinal force as well.
	var fx_limit: float = sqrt(maxf(pow(mu_long * weight, 2.0) - fy_total * fy_total, 0.0))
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
	water_depth_mm = float(data["dynamics"]["water_depth_reference_mm"])
	tire_temp_c = float(data["dynamics"]["tire_temp_warm_c"])
	abs_enabled = true
	abs_active = false
	wheel_locked = false
	last_slip_ratio = 0.0
	_abs_phase_s = 0.0
