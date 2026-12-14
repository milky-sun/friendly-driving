//! Reference calculations for friendly-driving.
//!
//! These formulas are the authoritative definitions. The GDScript vehicle
//! model mirrors them; `verification/python/verify.py` mirrors them again so
//! the checks can run even where cargo is unavailable.
//! All lengths in metres, angles in radians unless the name says otherwise.

use std::fs;
use std::path::Path;

#[derive(Debug, Clone)]
pub struct CarData {
    pub length_m: f64,
    pub width_m: f64,
    pub height_m: f64,
    pub wheelbase_m: f64,
    pub front_overhang_m: f64,
    pub rear_overhang_m: f64,
    pub track_front_m: f64,
    pub track_rear_m: f64,
    pub eye_lateral_m: f64,
    pub eye_height_m: f64,
    pub eye_forward_from_rear_axle_m: f64,
    pub max_road_wheel_angle_deg: f64,
    pub max_brake_decel_m_s2: f64,
    pub mass_kg: f64,
    pub front_weight_fraction: f64,
    pub cg_height_m: f64,
    pub mu_dry_asphalt: f64,
    pub mu_wet_asphalt: f64,
    pub mu_concrete_dry: f64,
    pub mu_concrete_wet: f64,
    pub mu_dirt_dry: f64,
    pub mu_dirt_wet: f64,
    pub mu_gravel_dry: f64,
    pub mu_gravel_wet: f64,
    pub rolling_resistance_coeff: f64,
    pub steering_inertia: f64,
    pub steering_damping: f64,
    pub creep_accel_m_s2: f64,
    pub aligning_stiffness_high: f64,
}

pub const G: f64 = 9.80665;

/// Extract a numeric value for `"key": <number>` from JSON text.
/// Keys in the shared car file are unique, which this relies on.
fn json_number(text: &str, key: &str) -> f64 {
    let needle = format!("\"{}\"", key);
    let start = text
        .find(&needle)
        .unwrap_or_else(|| panic!("key not found in car JSON: {key}"));
    let rest = &text[start + needle.len()..];
    let colon = rest.find(':').expect("colon after key");
    let rest = rest[colon + 1..].trim_start();
    let end = rest
        .find(|c: char| !(c.is_ascii_digit() || matches!(c, '.' | '-' | '+' | 'e' | 'E')))
        .unwrap_or(rest.len());
    rest[..end]
        .parse::<f64>()
        .unwrap_or_else(|_| panic!("bad number for key {key}: {}", &rest[..end]))
}

impl CarData {
    pub fn load(path: &Path) -> CarData {
        let text = fs::read_to_string(path)
            .unwrap_or_else(|e| panic!("cannot read {}: {e}", path.display()));
        CarData {
            length_m: json_number(&text, "length_m"),
            width_m: json_number(&text, "width_m"),
            height_m: json_number(&text, "height_m"),
            wheelbase_m: json_number(&text, "wheelbase_m"),
            front_overhang_m: json_number(&text, "front_overhang_m"),
            rear_overhang_m: json_number(&text, "rear_overhang_m"),
            track_front_m: json_number(&text, "track_front_m"),
            track_rear_m: json_number(&text, "track_rear_m"),
            eye_lateral_m: json_number(&text, "eye_lateral_m"),
            eye_height_m: json_number(&text, "eye_height_m"),
            eye_forward_from_rear_axle_m: json_number(&text, "eye_forward_from_rear_axle_m"),
            max_road_wheel_angle_deg: json_number(&text, "max_road_wheel_angle_deg"),
            max_brake_decel_m_s2: json_number(&text, "max_brake_decel_m_s2"),
            mass_kg: json_number(&text, "mass_kg"),
            front_weight_fraction: json_number(&text, "front_weight_fraction"),
            cg_height_m: json_number(&text, "cg_height_m"),
            mu_dry_asphalt: json_number(&text, "mu_dry_asphalt"),
            mu_wet_asphalt: json_number(&text, "mu_wet_asphalt"),
            mu_concrete_dry: json_number(&text, "mu_concrete_dry"),
            mu_concrete_wet: json_number(&text, "mu_concrete_wet"),
            mu_dirt_dry: json_number(&text, "mu_dirt_dry"),
            mu_dirt_wet: json_number(&text, "mu_dirt_wet"),
            mu_gravel_dry: json_number(&text, "mu_gravel_dry"),
            mu_gravel_wet: json_number(&text, "mu_gravel_wet"),
            rolling_resistance_coeff: json_number(&text, "rolling_resistance_coeff"),
            steering_inertia: json_number(&text, "inertia_kg_m2_road_wheel_equiv"),
            steering_damping: json_number(&text, "damping_nm_s_per_rad"),
            creep_accel_m_s2: json_number(&text, "creep_accel_m_s2"),
            aligning_stiffness_high: json_number(&text, "aligning_stiffness_high_speed_nm_per_rad"),
        }
    }

    pub fn max_steering_rad(&self) -> f64 {
        self.max_road_wheel_angle_deg.to_radians()
    }

    /// Turning radius of the rear-axle centre at a road-wheel angle.
    pub fn turning_radius_rear_axle(&self, steering_rad: f64) -> f64 {
        self.wheelbase_m / steering_rad.tan()
    }

    pub fn min_turning_radius_rear_axle(&self) -> f64 {
        self.turning_radius_rear_axle(self.max_steering_rad())
    }

    /// Radius traced by the outer front corner of the body at full lock.
    /// This is the number that decides whether the nose clears a wall.
    pub fn outer_front_corner_radius(&self) -> f64 {
        let r = self.min_turning_radius_rear_axle();
        let lateral = r + self.width_m / 2.0;
        let longitudinal = self.wheelbase_m + self.front_overhang_m;
        (lateral * lateral + longitudinal * longitudinal).sqrt()
    }

    /// Radius traced by the outer front tyre centre at full lock.
    /// This is the Japanese official "minimum turning radius" definition
    /// (5.0 m for the MXP10 Sienta); max steer angle is derived from it.
    pub fn outer_front_tyre_radius(&self) -> f64 {
        let r = self.min_turning_radius_rear_axle();
        ((r + self.track_front_m / 2.0).powi(2) + self.wheelbase_m.powi(2)).sqrt()
    }

    /// Inner-wheel difference at full lock: how much tighter the inner rear
    /// wheel tracks than the outer front wheel. This is why the rear wheel
    /// climbs the kerb on a left turn even when the nose cleared it.
    pub fn inner_wheel_difference(&self) -> f64 {
        let r = self.min_turning_radius_rear_axle();
        let inner_rear = r - self.track_rear_m / 2.0;
        let outer_front = ((r + self.track_front_m / 2.0).powi(2) + self.wheelbase_m.powi(2)).sqrt();
        outer_front - inner_rear
    }

    /// Analytic trajectory under constant speed/steering for `t` seconds.
    /// Returns (forward_m, left_m, heading_rad) from the start pose,
    /// rear-axle centre, starting heading straight ahead.
    pub fn trajectory(&self, speed_m_s: f64, steering_rad: f64, t: f64) -> (f64, f64, f64) {
        if steering_rad.abs() < 1e-9 {
            return (speed_m_s * t, 0.0, 0.0);
        }
        let r = self.turning_radius_rear_axle(steering_rad);
        let heading = speed_m_s * t / r;
        (r * heading.sin(), r * (1.0 - heading.cos()), heading)
    }

    /// Brake deceleration: system capability capped by friction limit mu*g.
    pub fn brake_decel(&self, mu: f64) -> f64 {
        self.max_brake_decel_m_s2.min(mu * G)
    }

    /// Braking distance including reaction distance, dry asphalt.
    pub fn braking_distance(&self, speed_m_s: f64, reaction_s: f64) -> f64 {
        self.braking_distance_mu(speed_m_s, reaction_s, self.mu_dry_asphalt)
    }

    pub fn braking_distance_mu(&self, speed_m_s: f64, reaction_s: f64, mu: f64) -> f64 {
        speed_m_s * reaction_s + speed_m_s * speed_m_s / (2.0 * self.brake_decel(mu))
    }

    /// Ackermann inner/outer front-wheel angles (deg) at full lock.
    pub fn ackermann_full_lock_deg(&self) -> (f64, f64) {
        let r = self.min_turning_radius_rear_axle();
        let inner = (self.wheelbase_m / (r - self.track_front_m / 2.0)).atan().to_degrees();
        let outer = (self.wheelbase_m / (r + self.track_front_m / 2.0)).atan().to_degrees();
        (inner, outer)
    }

    /// Longitudinal load transfer to the front axle (N) at a given decel (m/s^2).
    pub fn load_transfer_front_n(&self, decel_m_s2: f64) -> f64 {
        self.mass_kg * decel_m_s2 * self.cg_height_m / self.wheelbase_m
    }

    pub fn rolling_resistance_decel(&self) -> f64 {
        self.rolling_resistance_coeff * G
    }

    /// Front-wheel-drive traction-limited acceleration (static front load).
    pub fn traction_limited_accel(&self, mu: f64) -> f64 {
        mu * self.front_weight_fraction * G
    }

    /// Steering return damping ratio at speed: c / (2*sqrt(k*I)).
    pub fn steering_damping_ratio(&self) -> f64 {
        self.steering_damping / (2.0 * (self.aligning_stiffness_high * self.steering_inertia).sqrt())
    }

    /// Gravity acceleration along a slope of the given grade (rise/run),
    /// positive uphill = decelerating: a = g*sin(atan(grade)).
    /// School slope: gentle 7% -> 0.68 m/s2, steep 11% -> 1.07 m/s2.
    /// AT creep torque cap (0.85 m/s2) sits between them: creep holds the
    /// gentle slope, rolls back on the steep one.
    pub fn slope_gravity_accel(&self, grade: f64) -> f64 {
        G * grade / (1.0 + grade * grade).sqrt()
    }

    /// Does the body fit in a parking bay, and with what margin per side/end?
    /// Returns (fits, side_margin_m, end_margin_m).
    pub fn parking_bay_fit(&self, bay_width_m: f64, bay_length_m: f64) -> (bool, f64, f64) {
        let side = (bay_width_m - self.width_m) / 2.0;
        let end = (bay_length_m - self.length_m) / 2.0;
        (side >= 0.0 && end >= 0.0, side, end)
    }

    /// Angle (deg, + = left) from the eye point to a front corner.
    /// side: -1 = left corner, +1 = right corner.
    pub fn eye_angle_to_front_corner_deg(&self, side: f64) -> f64 {
        let corner_x = side * self.width_m / 2.0;
        let corner_fwd = self.wheelbase_m + self.front_overhang_m;
        let dx = self.eye_lateral_m - corner_x; // + when corner is to the left of the eye
        let dfwd = corner_fwd - self.eye_forward_from_rear_axle_m;
        dx.atan2(dfwd).to_degrees()
    }
}

/// Geometrically calibrated vertical FOV from display height and viewing distance.
pub fn calibrated_vertical_fov_deg(display_height_m: f64, viewing_distance_m: f64) -> f64 {
    (2.0 * ((display_height_m / 2.0) / viewing_distance_m).atan()).to_degrees()
}
