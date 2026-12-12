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
    // 2.75 / tan(35 deg)
    close(c.min_turning_radius_rear_axle(), 3.927, 0.005);
    assert!(c.outer_front_corner_radius() > c.min_turning_radius_rear_axle() + 1.0);
    // Outer-front vs inner-rear trajectory gap at full lock: ~2.2 m here.
    let diff = c.inner_wheel_difference();
    close(diff, 2.23, 0.05);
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
    // 40 km/h = 11.111 m/s; 11.111 + 11.111^2 / 12 = 21.40 m at 6 m/s^2.
    close(c.braking_distance(40.0 / 3.6, 1.0), 21.40, 0.05);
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
