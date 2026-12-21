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

#[test]
fn slip_curve_and_abs() {
    let c = car();
    // Peak = 1.0 at the peak slip ratio, locked = sliding ratio.
    close(c.slip_mu_factor(c.slip_peak_ratio_dry, false), 1.0, 1e-9);
    close(c.slip_mu_factor(c.slip_peak_ratio_wet, true), 1.0, 1e-9);
    close(c.slip_mu_factor(1.0, false), c.sliding_mu_ratio_dry, 1e-9);
    close(c.slip_mu_factor(1.0, true), c.sliding_mu_ratio_wet, 1e-9);
    close(c.slip_mu_factor(0.0, false), 0.0, 1e-12);
    // Rising branch is steep: half the peak force by ~3% slip dry.
    let half = c.slip_mu_factor(0.03, false);
    assert!(half > 0.35 && half < 0.55, "mu factor at 3% slip {half}");
    // ABS mean efficiency sits between sliding and perfect threshold,
    // closer to peak; wet sliding penalty is larger than dry.
    assert!(c.sliding_mu_ratio_dry < c.abs_efficiency_dry && c.abs_efficiency_dry < 1.0);
    assert!(c.sliding_mu_ratio_wet < c.abs_efficiency_wet && c.abs_efficiency_wet < 1.0);
    assert!(c.sliding_mu_ratio_wet < c.sliding_mu_ratio_dry);
    // Load sensitivity exponent in the literature band (q = 1-exp = 0.85).
    assert!(c.tire_load_sensitivity_exponent > 0.09 && c.tire_load_sensitivity_exponent < 0.21);
}

#[test]
fn water_and_tire_temp() {
    let c = car();
    // Horne speed at 230 kPa: 6.35*sqrt(230) = 96.3 km/h.
    close(c.hydroplaning_speed_kmh(), 96.3, 0.5);
    // Reference depth = table wet mu at low speed, warm tire.
    close(c.peak_mu(c.mu_wet_asphalt, true, 5.0, 0.5, 40.0), 0.45, 1e-9);
    // Deep water at 100 km/h collapses mu toward the film floor;
    // at 40 km/h the same depth costs much less.
    let deep100 = c.peak_mu(c.mu_wet_asphalt, true, 100.0 / 3.6, 3.0, 40.0);
    let deep40 = c.peak_mu(c.mu_wet_asphalt, true, 40.0 / 3.6, 3.0, 40.0);
    assert!(deep100 < 0.15, "deep-water mu at 100 km/h {deep100}");
    assert!(deep40 > 0.30, "deep-water mu at 40 km/h {deep40}");
    // Damp (0.1 mm) is slightly grippier than the wet reference.
    assert!(c.peak_mu(c.mu_wet_asphalt, true, 5.0, 0.1, 40.0) > 0.45);
    // Tire temperature: cold < mild < warm; overheated falls again.
    assert!(c.tire_temp_mu_factor(-5.0) < c.tire_temp_mu_factor(5.0));
    assert!(c.tire_temp_mu_factor(5.0) < c.tire_temp_mu_factor(20.0));
    close(c.tire_temp_mu_factor(40.0), 1.0, 1e-12);
    assert!(c.tire_temp_mu_factor(120.0) < 1.0);
    // Load transfer costs total grip (load sensitivity).
    let mu_static = c.load_weighted_mu(0.85, 0.0);
    let mu_braking = c.load_weighted_mu(0.85, -7.5);
    close(mu_static, 0.85, 1e-9);
    assert!(mu_braking < mu_static - 0.005, "weighted mu braking {mu_braking}");
}

#[test]
fn stopping_sim_abs_vs_locked() {
    let c = car();
    // Preset full pedal, reference water depth, warm tires. These mirror
    // the GDScript harness numbers (docs/physics.md) within a few cm.
    for (kmh, dry_abs, wet_abs, wet_locked) in [
        (40.0, 8.55, 15.26, 20.58),
        (60.0, 18.84, 34.60, 46.91),
        (100.0, 51.24, 98.13, 132.12),
    ] {
        let (d_dry, _) = c.stopping_sim(kmh, false, true, c.max_brake_decel_m_s2, 0.5, 40.0);
        let (d_wet, _) = c.stopping_sim(kmh, true, true, c.max_brake_decel_m_s2, 0.5, 40.0);
        let (d_lock, _) = c.stopping_sim(kmh, true, false, c.max_brake_decel_m_s2, 0.5, 40.0);
        close(d_dry, dry_abs, 0.35);
        close(d_wet, wet_abs, 0.35);
        close(d_lock, wet_locked, 0.5);
        // Locked wet stops ~35% longer than ABS (measured ~37%).
        assert!(d_lock > d_wet * 1.25, "locked/ABS wet at {kmh}: {d_lock} vs {d_wet}");
        assert!(d_wet > d_dry * 1.5);
    }
    // Dry locked needs over-press beyond the 7.5 demand cap (pre-ABS car,
    // cap 10.5): sliding mu then stops longer than ABS/system-limited.
    let (dry_abs60, _) = c.stopping_sim(60.0, false, true, c.max_brake_decel_m_s2, 0.5, 40.0);
    let (dry_lock60, _) = c.stopping_sim(60.0, false, false, 10.5, 0.5, 40.0);
    assert!(dry_lock60 > dry_abs60 * 1.1, "dry locked {dry_lock60} vs ABS {dry_abs60}");
    // Deep water at 100 km/h is dramatically longer than reference depth.
    let (deep, _) = c.stopping_sim(100.0, true, true, c.max_brake_decel_m_s2, 3.0, 40.0);
    let (refd, _) = c.stopping_sim(100.0, true, true, c.max_brake_decel_m_s2, 0.5, 40.0);
    assert!(deep > refd * 1.8, "deep water {deep} vs reference {refd}");
}
