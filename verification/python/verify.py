#!/usr/bin/env python3
"""Mirror of the Rust verification crate (verification/src/lib.rs).

Exists so the checks actually run where cargo is unavailable. Formulas must
stay identical to the Rust reference; if they ever disagree, Rust wins and
this file is the bug.
"""
import json
import math
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CAR = json.loads((ROOT / "data/cars/sienta_class.json").read_text())
DISPLAY = json.loads((ROOT / "data/display_calibration.json").read_text())

d = CAR["dimensions_m"]
eye = CAR["eye_point_m"]
L = d["wheelbase_m"]
W = d["width_m"]
MAX_STEER = math.radians(CAR["steering"]["max_road_wheel_angle_deg"])
BRAKE = CAR["powertrain_at"]["max_brake_decel_m_s2"]

failures = []


def check(name, got, want, tol):
    ok = abs(got - want) <= tol
    print(f"{'ok  ' if ok else 'FAIL'} {name}: {got:.4f} (expected {want:.4f} ± {tol})")
    if not ok:
        failures.append(name)


def turning_radius(steer):
    return L / math.tan(steer)


def trajectory(speed, steer, t):
    if abs(steer) < 1e-9:
        return speed * t, 0.0, 0.0
    r = turning_radius(steer)
    heading = speed * t / r
    return r * math.sin(heading), r * (1 - math.cos(heading)), heading


# Dimensions add up.
check("wheelbase+overhangs = length",
      L + d["front_overhang_m"] + d["rear_overhang_m"], d["length_m"], 1e-9)

r_min = turning_radius(MAX_STEER)
print(f"min turning radius (rear-axle centre): {r_min:.3f} m")
check("min turning radius", r_min, 3.43, 0.01)
outer_tyre = math.hypot(r_min + d["track_front_m"] / 2, L)
print(f"outer front tyre radius at full lock: {outer_tyre:.3f} m (official turning radius 5.0 m)")
check("official turning radius (outer tyre centre)", outer_tyre, 5.0, 0.01)

outer_corner = math.hypot(r_min + W / 2, L + d["front_overhang_m"])
print(f"outer front corner radius at full lock: {outer_corner:.3f} m")

inner_diff = math.hypot(r_min + d["track_front_m"] / 2, L) - (r_min - d["track_rear_m"] / 2)
print(f"inner-wheel difference at full lock: {inner_diff:.3f} m")
# Outer-front vs inner-rear trajectory gap at full lock; ~2.2 m for this class.
check("inner-wheel difference", inner_diff, 2.31, 0.05)

# Quarter turn at full lock ends at (R, R), heading 90 degrees.
t_quarter = (math.pi / 2 * r_min) / 1.0
fwd, left, heading = trajectory(1.0, MAX_STEER, t_quarter)
check("quarter-turn forward", fwd, r_min, 1e-6)
check("quarter-turn left", left, r_min, 1e-6)
check("quarter-turn heading deg", math.degrees(heading), 90.0, 1e-6)

fwd, left, heading = trajectory(2.0, math.radians(20.0), 3.0)
print(f"trajectory 2 m/s, 20 deg, 3 s: forward {fwd:.3f} m, left {left:.3f} m, "
      f"heading {math.degrees(heading):.1f} deg")

# Numeric integration (what GDScript does, midpoint) vs analytic circle.
pos_x = pos_z = 0.0  # Godot coords: forward = -Z, left turn heading +
head = 0.0
speed, steer, dt = 1.0, MAX_STEER, 1.0 / 60.0
for _ in range(int(t_quarter / dt)):
    yaw_rate = speed / L * math.tan(steer)
    mid = head + yaw_rate * dt / 2
    pos_x += -math.sin(mid) * speed * dt
    pos_z += -math.cos(mid) * speed * dt
    head += yaw_rate * dt
print(f"numeric quarter turn: pos ({pos_x:.3f}, {pos_z:.3f}), heading {math.degrees(head):.2f} deg")
check("numeric vs analytic x (=-R)", pos_x, -r_min, 0.05)
check("numeric vs analytic z (=-R)", pos_z, -r_min, 0.05)

# FOV calibration.
vfov = math.degrees(2 * math.atan((DISPLAY["display_height_m"] / 2) / DISPLAY["viewing_distance_m"]))
print(f"calibrated vertical FOV: {vfov:.2f} deg "
      f"(display {DISPLAY['display_height_m']} m, distance {DISPLAY['viewing_distance_m']} m)")
check("vertical FOV (default 0.215m/0.55m)", vfov, 22.12, 0.05)
hfov = math.degrees(2 * math.atan(math.tan(math.radians(vfov) / 2) * 16 / 9))
print(f"horizontal FOV at 16:9: {hfov:.2f} deg")
check("horizontal FOV 16:9", hfov, 38.36, 0.1)

# Braking.
for kmh in (20, 30, 40, 60):
    v = kmh / 3.6
    dist = v * 1.0 + v * v / (2 * BRAKE)
    print(f"braking from {kmh} km/h (1 s reaction): {dist:.2f} m")
# Brake system capability capped by friction limit mu*g.
dyn = CAR["dynamics"]
G = 9.80665
decel_dry = min(BRAKE, dyn["mu_dry_asphalt"] * G)
decel_wet = min(BRAKE, dyn["mu_wet_asphalt"] * G)
print(f"max brake decel dry: {decel_dry:.2f} m/s2, wet: {decel_wet:.2f} m/s2")
check("brake decel dry", decel_dry, 7.50, 0.01)
check("brake decel wet", decel_wet, 4.41, 0.01)
check("braking 40 km/h dry", (40 / 3.6) + (40 / 3.6) ** 2 / (2 * decel_dry), 19.34, 0.05)
wet40 = (40 / 3.6) + (40 / 3.6) ** 2 / (2 * decel_wet)
print(f"braking from 40 km/h wet (1 s reaction): {wet40:.2f} m")
check("braking 40 km/h wet", wet40, 25.10, 0.05)
# Surface mu table (docs/physics.md): analytic 40 km/h + 1 s reaction.
for key, expected in [("mu_concrete_dry", 19.34), ("mu_concrete_wet", 21.60),
                      ("mu_dirt_dry", 22.56), ("mu_dirt_wet", 29.10),
                      ("mu_gravel_dry", 23.70), ("mu_gravel_wet", 29.10)]:
    dec = min(BRAKE, dyn[key] * G)
    dist = (40 / 3.6) + (40 / 3.6) ** 2 / (2 * dec)
    print(f"braking 40 km/h {key}: mu={dyn[key]:.2f} decel={dec:.2f} dist={dist:.2f} m")
    check(f"braking 40 km/h {key}", dist, expected, 0.05)
print(f"max lateral accel dry: {dyn['mu_dry_asphalt']*G:.2f} m/s2, wet: {dyn['mu_wet_asphalt']*G:.2f} m/s2")
# Ackermann at full lock: inner wheel steers more than outer.
track = d["track_front_m"]
inner = math.degrees(math.atan(L / (r_min - track / 2)))
outer = math.degrees(math.atan(L / (r_min + track / 2)))
print(f"Ackermann full lock: inner {inner:.1f} deg, outer {outer:.1f} deg")
check("ackermann inner", inner, 45.7, 0.2)
check("ackermann outer", outer, 33.4, 0.2)
# Load transfer under 0.5g braking: delta Fz = m*a*h/L.
m = dyn["mass_kg"]; h = dyn["cg_height_m"]
transfer = m * 0.5 * G * h / L
print(f"load transfer at 0.5g braking: {transfer:.0f} N to front axle")
check("load transfer 0.5g", transfer, 1373, 5)
fz_front_static = m * G * dyn["front_weight_fraction"]
print(f"static front axle load: {fz_front_static:.0f} N ({dyn['front_weight_fraction']*100:.0f}%)")
# Rolling resistance + traction-limited accel (front-wheel drive).
rr_decel = dyn["rolling_resistance_coeff"] * G
print(f"rolling resistance decel: {rr_decel:.3f} m/s2")
check("rolling resistance decel", rr_decel, 0.108, 0.002)
traction_accel = dyn["mu_dry_asphalt"] * fz_front_static / m
print(f"traction-limited accel dry (static front load): {traction_accel:.2f} m/s2")
check("traction accel dry", traction_accel, 4.83, 0.02)
traction_wet = dyn["mu_wet_asphalt"] * fz_front_static / m
print(f"traction-limited accel wet: {traction_wet:.2f} m/s2")
# Steering return: second-order system released from 20 deg at speed.
st = CAR["steering"]
k = st["aligning_stiffness_high_speed_nm_per_rad"]
c = st["damping_nm_s_per_rad"]; inertia = st["inertia_kg_m2_road_wheel_equiv"]
zeta = c / (2 * math.sqrt(k * inertia))
print(f"steering return damping ratio at speed: {zeta:.2f}")
check("steering damping ratio", zeta, 0.42, 0.02)
ang = math.radians(20.0); vel = 0.0; dt = 1/240; settle = None; overshoot = 0.0
for i in range(240*4):
    torque = -k * ang - c * vel - st["friction_torque_nm"] * math.tanh(vel/0.02)
    vel += torque / inertia * dt; ang += vel * dt
    overshoot = min(overshoot, ang)
    if settle is None and abs(math.degrees(ang)) < 1.0:
        settle = i * dt
print(f"steering release from 20 deg: settles <1 deg at {settle:.2f} s, overshoot {math.degrees(overshoot):.1f} deg")
check("steering settle time", settle, 0.45, 0.3)

# Parking bay fit.
side = (2.5 - W) / 2
end = (5.0 - d["length_m"]) / 2
print(f"parking bay 2.5 x 5.0 m: fits={side >= 0 and end >= 0}, "
      f"side margin {side:.3f} m, end margin {end:.3f} m")
check("bay side margin", side, 0.4025, 1e-9)
check("bay end margin", end, 0.37, 1e-9)

# Eye angles to front corners (right-hand drive asymmetry).
for label, side_sign in (("left", -1.0), ("right", 1.0)):
    corner_x = side_sign * W / 2
    corner_fwd = L + d["front_overhang_m"]
    ang = math.degrees(math.atan2(eye["eye_lateral_m"] - corner_x,
                                  corner_fwd - eye["eye_forward_from_rear_axle_m"]))
    print(f"eye angle to {label} front corner: {ang:.1f} deg")

# Slope gravity (school slope: gentle 7%, steep 11%; height 1.54 m).
def slope_accel(grade):
    return G * grade / math.sqrt(1.0 + grade * grade)
for grade in (0.07, 0.11):
    print(f"slope gravity {grade*100:.0f}%: {slope_accel(grade):.3f} m/s2")
check("slope gravity 7%", slope_accel(0.07), 0.68, 0.01)
check("slope gravity 11%", slope_accel(0.11), 1.07, 0.01)
creep_cap = CAR["powertrain_at"]["creep_accel_m_s2"]
print(f"creep torque cap: {creep_cap:.2f} m/s2 (holds 7%, rolls back on 11%)")
check("creep cap between slope gravities",
      1.0 if slope_accel(0.07) < creep_cap < slope_accel(0.11) else 0.0, 1.0, 0.0)

# --- Tire/brake refinement (2026-12-21): slip curve, ABS vs locked,
# water depth/hydroplaning, tire temperature. Mirror of lib.rs. ---
def slip_mu_factor(slip, wet):
    s_peak = dyn["slip_peak_ratio_wet" if wet else "slip_peak_ratio_dry"]
    sliding = dyn["sliding_mu_ratio_wet" if wet else "sliding_mu_ratio_dry"]
    s = min(max(slip, 0.0), 1.0)
    if s <= s_peak:
        k = 18.0
        return (1 - math.exp(-k * s)) / (1 - math.exp(-k * s_peak))
    decay = (1 - math.exp(-(s - s_peak) / 0.25)) / (1 - math.exp(-(1 - s_peak) / 0.25))
    return 1 - (1 - sliding) * decay


def tire_temp_mu_factor(temp_c):
    pts = [(-5.0, 0.88), (5.0, 0.94), (20.0, 0.985), (40.0, 1.0), (80.0, 1.0), (120.0, 0.94)]
    if temp_c <= pts[0][0]:
        return pts[0][1]
    for i in range(len(pts) - 1):
        if temp_c <= pts[i + 1][0]:
            f = (temp_c - pts[i][0]) / (pts[i + 1][0] - pts[i][0])
            return pts[i][1] + (pts[i + 1][1] - pts[i][1]) * f
    return pts[-1][1]


def hydroplaning_speed_kmh():
    return 6.35 * math.sqrt(dyn["tire_pressure_kpa"])


def peak_mu(mu_table, wet, speed, water_mm, tire_temp):
    coeff = dyn["mu_speed_coeff_wet_per_m_s" if wet else "mu_speed_coeff_dry_per_m_s"]
    mu = mu_table * min(max(1 - coeff * max(abs(speed) - dyn["mu_speed_reference_m_s"], 0.0), 0.8), 1.0)
    if wet:
        h_ref = dyn["water_depth_reference_mm"]
        if water_mm > h_ref:
            depth_factor = min(max((water_mm - h_ref) / 2.5, 0.0), 1.0)
            v_ratio = abs(speed) * 3.6 / hydroplaning_speed_kmh()
            lift = min(max(v_ratio * v_ratio * depth_factor, 0.0), 0.92)
            mu = mu * (1 - lift) + dyn["hydroplaning_mu_floor"] * lift
        elif water_mm < h_ref:
            mu *= 1 + 0.12 * (h_ref - water_mm) / h_ref
    return mu * tire_temp_mu_factor(tire_temp)


def load_weighted_mu(mu_peak, accel):
    weight = m * G
    b = L * dyn["front_weight_fraction"]
    a = L - b
    fz_f = min(max(weight * b / L - m * accel * h / L, weight * 0.05), weight * 0.95)
    fz_r = min(max(weight * a / L + m * accel * h / L, weight * 0.05), weight * 0.95)
    e = dyn["tire_load_sensitivity_exponent"]
    mu_f = mu_peak * (fz_f / (weight * b / L)) ** (-e)
    mu_r = mu_peak * (fz_r / (weight * a / L)) ** (-e)
    return (mu_f * fz_f + mu_r * fz_r) / weight


def stopping_sim(kmh, wet, abs_enabled, demand_cap, water_mm=0.5, tire_temp=40.0):
    """Preset full pedal straight-line stop; mirror of lib.rs/GDScript."""
    pt = CAR["powertrain_at"]
    mu_table = dyn["mu_wet_asphalt" if wet else "mu_dry_asphalt"]
    dt = 1.0 / 60.0
    speed = kmh / 3.6
    dist = t = pressure = last_accel = abs_phase = 0.0
    brake_temp = 80.0
    while abs(speed) > 0.03 and t < 30.0:
        pressure += (1 - pressure) * (1 - math.exp(-dt / pt["brake_pressure_lag_tau_s"]))
        pedal = pressure
        if pedal < 0.85 and abs(speed) < 1.5:
            pedal *= 0.35 + 0.65 * min(max(abs(speed) / 1.5, 0.0), 1.0)
        mu_long = load_weighted_mu(peak_mu(mu_table, wet, speed, water_mm, tire_temp), last_accel)
        circle = mu_long * m * G
        fade_min = pt["brake_fade_min_effectiveness"]
        fade = min(max(1 - (1 - fade_min) * min(max(
            (brake_temp - pt["brake_fade_start_c"])
            / (pt["brake_fade_full_c"] - pt["brake_fade_start_c"]), 0.0), 1.0), fade_min), 1.0)
        demand = demand_cap * fade * pedal * m
        sliding = dyn["sliding_mu_ratio_wet" if wet else "sliding_mu_ratio_dry"]
        if demand <= circle:
            brake_fx = demand
        elif abs_enabled:
            eff_mean = dyn["abs_efficiency_wet" if wet else "abs_efficiency_dry"]
            abs_phase += dt
            eff = eff_mean + dyn["abs_cycle_amplitude"] * math.sin(
                2 * math.pi * dyn["abs_cycle_frequency_hz"] * abs_phase)
            x = min(max((abs(speed) - dyn["abs_cutout_low_m_s"])
                        / (dyn["abs_cutout_high_m_s"] - dyn["abs_cutout_low_m_s"]), 0.0), 1.0)
            cutout = x * x * (3 - 2 * x)
            brake_fx = circle * (sliding + (eff - sliding) * cutout)
        else:
            brake_fx = circle * sliding
        brake_temp += brake_fx * abs(speed) * dt / pt["brake_thermal_capacity_j_per_k"]
        brake_temp += (30.0 - brake_temp) * (1 - math.exp(-dt / 300.0))
        fx = -brake_fx
        if abs(speed) > 0.01:
            fx += -dyn["rolling_resistance_coeff"] * m * G \
                - 0.5 * dyn["air_density_kg_m3"] * dyn["drag_area_m2"] * speed * abs(speed)
        fx = min(max(fx, -circle), circle)
        accel = fx / m
        if abs(speed) < abs(accel) * dt and pressure > 0.5:
            t += dt
            break
        speed = max(speed + accel * dt, 0.0)
        dist += speed * dt
        last_accel = accel
        t += dt
    return dist, t


check("slip mu peak dry", slip_mu_factor(dyn["slip_peak_ratio_dry"], False), 1.0, 1e-9)
check("slip mu locked wet", slip_mu_factor(1.0, True), dyn["sliding_mu_ratio_wet"], 1e-9)
print(f"slip mu factor at 3% slip dry: {slip_mu_factor(0.03, False):.3f}")
print(f"hydroplaning speed deep water: {hydroplaning_speed_kmh():.1f} km/h "
      f"({dyn['tire_pressure_kpa']:.0f} kPa)")
check("hydroplaning speed", hydroplaning_speed_kmh(), 96.3, 0.5)
check("peak mu wet reference depth", peak_mu(dyn["mu_wet_asphalt"], True, 5.0, 0.5, 40.0), 0.45, 1e-9)
deep100 = peak_mu(dyn["mu_wet_asphalt"], True, 100 / 3.6, 3.0, 40.0)
print(f"peak mu wet 3mm water: 40 km/h {peak_mu(dyn['mu_wet_asphalt'], True, 40/3.6, 3.0, 40.0):.3f}, "
      f"100 km/h {deep100:.3f}")
check("deep water mu collapse 100 km/h", 1.0 if deep100 < 0.15 else 0.0, 1.0, 0.0)
print(f"tire temp factor: -5C {tire_temp_mu_factor(-5):.3f}, 5C {tire_temp_mu_factor(5):.3f}, "
      f"20C {tire_temp_mu_factor(20):.3f}, 40C {tire_temp_mu_factor(40):.3f}, 120C {tire_temp_mu_factor(120):.3f}")
mu_braking = load_weighted_mu(0.85, -7.5)
print(f"load-weighted mu dry: static {load_weighted_mu(0.85, 0.0):.4f}, "
      f"braking 7.5 m/s2 {mu_braking:.4f}")
check("load transfer costs grip", 1.0 if mu_braking < 0.845 else 0.0, 1.0, 0.0)
for kmh, dry_abs, wet_abs, wet_lock in [(40, 8.55, 15.26, 20.58),
                                        (60, 18.84, 34.60, 46.91),
                                        (100, 51.24, 98.13, 132.12)]:
    d_dry, _ = stopping_sim(kmh, False, True, BRAKE)
    d_wet, _ = stopping_sim(kmh, True, True, BRAKE)
    d_lock, _ = stopping_sim(kmh, True, False, BRAKE)
    d_dry_lock, _ = stopping_sim(kmh, False, False, 10.5)
    print(f"stopping sim {kmh} km/h: dry ABS {d_dry:.2f} m, dry locked(over-press) "
          f"{d_dry_lock:.2f} m, wet ABS {d_wet:.2f} m, wet locked {d_lock:.2f} m")
    check(f"stopping {kmh} dry ABS", d_dry, dry_abs, 0.35)
    check(f"stopping {kmh} wet ABS", d_wet, wet_abs, 0.35)
    check(f"stopping {kmh} wet locked", d_lock, wet_lock, 0.5)
deep, _ = stopping_sim(100, True, True, BRAKE, water_mm=3.0)
print(f"stopping sim 100 km/h wet 3mm water: {deep:.2f} m")
check("deep water stopping much longer", 1.0 if deep > 150 else 0.0, 1.0, 0.0)

print("FAILURES:", failures if failures else "none")
sys.exit(1 if failures else 0)
