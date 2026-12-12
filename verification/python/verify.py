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
check("min turning radius", r_min, 3.927, 0.005)

outer_corner = math.hypot(r_min + W / 2, L + d["front_overhang_m"])
print(f"outer front corner radius at full lock: {outer_corner:.3f} m")

inner_diff = math.hypot(r_min + d["track_m"] / 2, L) - (r_min - d["track_m"] / 2)
print(f"inner-wheel difference at full lock: {inner_diff:.3f} m")
# Outer-front vs inner-rear trajectory gap at full lock; ~2.2 m for this class.
check("inner-wheel difference", inner_diff, 2.23, 0.05)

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
check("braking 40 km/h", (40 / 3.6) + (40 / 3.6) ** 2 / (2 * BRAKE), 21.40, 0.05)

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

print("FAILURES:", failures if failures else "none")
sys.exit(1 if failures else 0)
