use friendly_driving_verification::{calibrated_vertical_fov_deg, CarData};
use std::path::PathBuf;

fn car() -> CarData {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    CarData::load(&manifest.join("../data/cars/sienta_class.json"))
}

fn close(a: f64, b: f64, tol: f64) {
    assert!((a - b).abs() < tol, "{a} vs {b} (tol {tol})");
}

#[test]
fn dimensions_add_up() {
    let c = car();
    close(c.wheelbase_m + c.front_overhang_m + c.rear_overhang_m, c.length_m, 1e-9);
    close(c.length_m, 4.26, 1e-9);
    close(c.width_m, 1.695, 1e-9);
}

#[test]
fn turning_radius() {
    let c = car();
    // 2.75 / tan(38.7 deg); max steer derived from official 5.0 m radius
    // (outer front tyre centre definition, Japanese spec convention).
    close(c.min_turning_radius_rear_axle(), 3.43, 0.01);
    close(c.outer_front_tyre_radius(), 5.0, 0.01);
    assert!(c.outer_front_corner_radius() > c.min_turning_radius_rear_axle() + 1.0);
    // Outer-front vs inner-rear trajectory gap at full lock: ~2.2 m here.
    let diff = c.inner_wheel_difference();
    close(diff, 2.31, 0.05);
}

#[test]
fn trajectory_quarter_turn() {
    let c = car();
    let r = c.min_turning_radius_rear_axle();
    // Drive a quarter circle at full lock: end at (forward=R, left=R), heading 90 deg.
    let speed = 1.0;
    let t = (std::f64::consts::FRAC_PI_2 * r) / speed;
    let (fwd, left, heading) = c.trajectory(speed, c.max_steering_rad(), t);
    close(fwd, r, 1e-6);
    close(left, r, 1e-6);
    close(heading, std::f64::consts::FRAC_PI_2, 1e-9);
    // Straight line.
    let (fwd, left, heading) = c.trajectory(3.0, 0.0, 2.0);
    close(fwd, 6.0, 1e-9);
    close(left, 0.0, 1e-9);
    close(heading, 0.0, 1e-9);
}

#[test]
fn fov_calibration() {
    close(calibrated_vertical_fov_deg(0.20, 0.55), 20.61, 0.05);
    // Closer / bigger screen => wider FOV, monotonically.
    assert!(calibrated_vertical_fov_deg(0.30, 0.55) > calibrated_vertical_fov_deg(0.20, 0.55));
    assert!(calibrated_vertical_fov_deg(0.20, 0.40) > calibrated_vertical_fov_deg(0.20, 0.55));
}

#[test]
fn braking_distance() {
    let c = car();
    // Dry: brake system 7.5 m/s^2 is below mu*g = 8.34, so 7.5 governs.
    // 40 km/h = 11.111 m/s; 11.111 + 11.111^2 / 15 = 19.34 m.
    close(c.braking_distance(40.0 / 3.6, 1.0), 19.34, 0.05);
    // Wet: mu*g = 4.41 m/s^2 governs (mu=0.45); distance grows to 25.10 m.
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_wet_asphalt), 25.10, 0.05);
    close(c.brake_decel(c.mu_wet_asphalt), 4.41, 0.01);
    // Surface mu table (docs/physics.md): analytic 40 km/h + 1 s reaction.
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_concrete_dry), 19.34, 0.05);
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_concrete_wet), 21.60, 0.05);
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_dirt_dry), 22.55, 0.05);
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_dirt_wet), 29.10, 0.05);
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_gravel_dry), 23.70, 0.05);
    close(c.braking_distance_mu(40.0 / 3.6, 1.0, c.mu_gravel_wet), 29.10, 0.05);
    assert!(c.braking_distance(60.0 / 3.6, 1.0) > c.braking_distance(30.0 / 3.6, 1.0) * 2.0);
}

#[test]
fn parking_bay() {
    let c = car();
    let (fits, side, end) = c.parking_bay_fit(2.5, 5.0);
    assert!(fits);
    close(side, (2.5 - 1.695) / 2.0, 1e-9);
    close(end, (5.0 - 4.26) / 2.0, 1e-9);
    let (fits_narrow, _, _) = c.parking_bay_fit(1.6, 5.0);
    assert!(!fits_narrow);
}

#[test]
fn eye_angles() {
    let c = car();
    // Right-hand drive: the left front corner is much further across the
    // visual field than the right one. This asymmetry is the point.
    let left = c.eye_angle_to_front_corner_deg(-1.0);
    let right = c.eye_angle_to_front_corner_deg(1.0);
    assert!(left > 25.0, "left corner angle {left}");
    assert!(right < 0.0 && right > -15.0, "right corner angle {right}");
}

#[test]
fn dynamics_numbers() {
    let c = car();
    let (inner, outer) = c.ackermann_full_lock_deg();
    close(inner, 45.7, 0.2);
    close(outer, 33.4, 0.2);
    assert!(inner > outer + 5.0);
    // 0.5g braking load transfer: m*a*h/L = 1400*4.903*0.55/2.75.
    close(c.load_transfer_front_n(0.5 * 9.80665), 1373.0, 5.0);
    close(c.rolling_resistance_decel(), 0.108, 0.002);
    close(c.traction_limited_accel(c.mu_dry_asphalt), 4.83, 0.02);
    close(c.traction_limited_accel(c.mu_wet_asphalt), 2.56, 0.02);
    // Steering return should be well damped but not overdamped-dead.
    let zeta = c.steering_damping_ratio();
    assert!(zeta > 0.4 && zeta < 0.9, "zeta {zeta}");
}

#[test]
fn slope_gravity() {
    let c = car();
    // Gentle 7% and steep 11% school slope (施行規則別表第3 ranges).
    close(c.slope_gravity_accel(0.07), 0.68, 0.01);
    close(c.slope_gravity_accel(0.11), 1.07, 0.01);
    close(c.slope_gravity_accel(0.0), 0.0, 1e-12);
    // Creep torque cap between the two: holds gentle, rolls back on steep.
    assert!(c.creep_accel_m_s2 > c.slope_gravity_accel(0.07));
    assert!(c.creep_accel_m_s2 < c.slope_gravity_accel(0.11));
    // Parking brake / brake system capability far exceeds slope gravity.
    assert!(c.max_brake_decel_m_s2 > c.slope_gravity_accel(0.125));
}
