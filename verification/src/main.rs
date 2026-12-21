use friendly_driving_verification::{calibrated_vertical_fov_deg, CarData};
use std::path::PathBuf;

fn main() {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let car_path = manifest.join("../data/cars/sienta_class.json");
    let car = CarData::load(&car_path);
    println!("car: {:.3} x {:.3} x {:.3} m, wheelbase {:.3} m", car.length_m, car.width_m, car.height_m, car.wheelbase_m);
    println!("min turning radius (rear-axle centre): {:.3} m", car.min_turning_radius_rear_axle());
    println!("outer front corner radius at full lock: {:.3} m", car.outer_front_corner_radius());
    println!("inner-wheel difference at full lock:    {:.3} m", car.inner_wheel_difference());
    let (fwd, left, heading) = car.trajectory(2.0, 20.0_f64.to_radians(), 3.0);
    println!("trajectory 2 m/s, 20 deg, 3 s: forward {:.3} m, left {:.3} m, heading {:.1} deg", fwd, left, heading.to_degrees());
    println!("calibrated vertical FOV (0.20 m screen, 0.55 m): {:.2} deg", calibrated_vertical_fov_deg(0.20, 0.55));
    for kmh in [20.0, 30.0, 40.0, 60.0] {
        println!("braking from {:.0} km/h (1 s reaction): {:.2} m", kmh, car.braking_distance(kmh / 3.6, 1.0));
    }
    let (fits, side, end) = car.parking_bay_fit(2.5, 5.0);
    println!("parking bay 2.5 x 5.0 m: fits={fits}, side margin {side:.3} m, end margin {end:.3} m");
    println!("eye angle to left front corner:  {:.1} deg", car.eye_angle_to_front_corner_deg(-1.0));
    println!("eye angle to right front corner: {:.1} deg", car.eye_angle_to_front_corner_deg(1.0));
    println!("brake decel dry: {:.2} m/s2, wet: {:.2} m/s2", car.brake_decel(car.mu_dry_asphalt), car.brake_decel(car.mu_wet_asphalt));
    println!("braking 40 km/h wet (1 s reaction): {:.2} m", car.braking_distance_mu(40.0/3.6, 1.0, car.mu_wet_asphalt));
    let (inner, outer) = car.ackermann_full_lock_deg();
    println!("Ackermann full lock: inner {inner:.1} deg, outer {outer:.1} deg");
    println!("load transfer 0.5g braking: {:.0} N", car.load_transfer_front_n(0.5*9.80665));
    println!("steering damping ratio: {:.2}", car.steering_damping_ratio());
    println!("hydroplaning speed (deep water, {:.0} kPa): {:.1} km/h", car.tire_pressure_kpa, car.hydroplaning_speed_kmh());
    // Stopping sim: preset full pedal, reference water depth, warm tires.
    for kmh in [40.0, 60.0, 100.0] {
        let (dry_abs, _) = car.stopping_sim(kmh, false, true, car.max_brake_decel_m_s2, 0.5, 40.0);
        let (wet_abs, _) = car.stopping_sim(kmh, true, true, car.max_brake_decel_m_s2, 0.5, 40.0);
        let (wet_lock, _) = car.stopping_sim(kmh, true, false, car.max_brake_decel_m_s2, 0.5, 40.0);
        let (dry_lock, _) = car.stopping_sim(kmh, false, false, 10.5, 0.5, 40.0);
        println!("stopping sim {kmh:.0} km/h: dry ABS {dry_abs:.2} m, dry locked(over-press) {dry_lock:.2} m, wet ABS {wet_abs:.2} m, wet locked {wet_lock:.2} m");
    }
}
