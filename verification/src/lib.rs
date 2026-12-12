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
    pub track_m: f64,
    pub eye_lateral_m: f64,
    pub eye_height_m: f64,
    pub eye_forward_from_rear_axle_m: f64,
    pub max_road_wheel_angle_deg: f64,
    pub max_brake_decel_m_s2: f64,
}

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
            track_m: json_number(&text, "track_m"),
            eye_lateral_m: json_number(&text, "eye_lateral_m"),
            eye_height_m: json_number(&text, "eye_height_m"),
            eye_forward_from_rear_axle_m: json_number(&text, "eye_forward_from_rear_axle_m"),
            max_road_wheel_angle_deg: json_number(&text, "max_road_wheel_angle_deg"),
            max_brake_decel_m_s2: json_number(&text, "max_brake_decel_m_s2"),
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

    /// Inner-wheel difference at full lock: how much tighter the inner rear
    /// wheel tracks than the outer front wheel. This is why the rear wheel
    /// climbs the kerb on a left turn even when the nose cleared it.
    pub fn inner_wheel_difference(&self) -> f64 {
        let r = self.min_turning_radius_rear_axle();
        let inner_rear = r - self.track_m / 2.0;
        let outer_front = ((r + self.track_m / 2.0).powi(2) + self.wheelbase_m.powi(2)).sqrt();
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

    /// Braking distance including reaction distance.
    pub fn braking_distance(&self, speed_m_s: f64, reaction_s: f64) -> f64 {
        speed_m_s * reaction_s + speed_m_s * speed_m_s / (2.0 * self.max_brake_decel_m_s2)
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
