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
    // Tire/brake refinement (2026-12-21), mirrored in vehicle_model.gd.
    pub drag_area_m2: f64,
    pub air_density_kg_m3: f64,
    pub tire_load_sensitivity_exponent: f64,
    pub slip_peak_ratio_dry: f64,
    pub slip_peak_ratio_wet: f64,
    pub sliding_mu_ratio_dry: f64,
    pub sliding_mu_ratio_wet: f64,
    pub abs_efficiency_dry: f64,
    pub abs_efficiency_wet: f64,
    pub abs_cycle_frequency_hz: f64,
    pub abs_cycle_amplitude: f64,
    pub abs_cutout_low_m_s: f64,
    pub abs_cutout_high_m_s: f64,
    pub mu_speed_reference_m_s: f64,
    pub mu_speed_coeff_dry_per_m_s: f64,
    pub mu_speed_coeff_wet_per_m_s: f64,
    pub tire_pressure_kpa: f64,
    pub water_depth_reference_mm: f64,
    pub hydroplaning_mu_floor: f64,
    pub brake_pressure_lag_tau_s: f64,
    pub brake_fade_start_c: f64,
    pub brake_fade_full_c: f64,
    pub brake_fade_min_effectiveness: f64,
    pub brake_thermal_capacity_j_per_k: f64,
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
            drag_area_m2: json_number(&text, "drag_area_m2"),
            air_density_kg_m3: json_number(&text, "air_density_kg_m3"),
            tire_load_sensitivity_exponent: json_number(&text, "tire_load_sensitivity_exponent"),
            slip_peak_ratio_dry: json_number(&text, "slip_peak_ratio_dry"),
            slip_peak_ratio_wet: json_number(&text, "slip_peak_ratio_wet"),
            sliding_mu_ratio_dry: json_number(&text, "sliding_mu_ratio_dry"),
            sliding_mu_ratio_wet: json_number(&text, "sliding_mu_ratio_wet"),
            abs_efficiency_dry: json_number(&text, "abs_efficiency_dry"),
            abs_efficiency_wet: json_number(&text, "abs_efficiency_wet"),
            abs_cycle_frequency_hz: json_number(&text, "abs_cycle_frequency_hz"),
            abs_cycle_amplitude: json_number(&text, "abs_cycle_amplitude"),
            abs_cutout_low_m_s: json_number(&text, "abs_cutout_low_m_s"),
            abs_cutout_high_m_s: json_number(&text, "abs_cutout_high_m_s"),
            mu_speed_reference_m_s: json_number(&text, "mu_speed_reference_m_s"),
            mu_speed_coeff_dry_per_m_s: json_number(&text, "mu_speed_coeff_dry_per_m_s"),
            mu_speed_coeff_wet_per_m_s: json_number(&text, "mu_speed_coeff_wet_per_m_s"),
            tire_pressure_kpa: json_number(&text, "tire_pressure_kpa"),
            water_depth_reference_mm: json_number(&text, "water_depth_reference_mm"),
            hydroplaning_mu_floor: json_number(&text, "hydroplaning_mu_floor"),
            brake_pressure_lag_tau_s: json_number(&text, "brake_pressure_lag_tau_s"),
            brake_fade_start_c: json_number(&text, "brake_fade_start_c"),
            brake_fade_full_c: json_number(&text, "brake_fade_full_c"),
            brake_fade_min_effectiveness: json_number(&text, "brake_fade_min_effectiveness"),
            brake_thermal_capacity_j_per_k: json_number(&text, "brake_thermal_capacity_j_per_k"),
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

    /// Normalized longitudinal mu vs slip ratio (1.0 at the peak).
    /// Mirror of VehicleModel.slip_mu_factor: peak 0.15 dry / 0.12 wet,
    /// locked sliding 0.78 / 0.65 of peak.
    pub fn slip_mu_factor(&self, slip: f64, wet: bool) -> f64 {
        let s_peak = if wet { self.slip_peak_ratio_wet } else { self.slip_peak_ratio_dry };
        let sliding = if wet { self.sliding_mu_ratio_wet } else { self.sliding_mu_ratio_dry };
        let s = slip.clamp(0.0, 1.0);
        if s <= s_peak {
            let k = 18.0;
            (1.0 - (-k * s).exp()) / (1.0 - (-k * s_peak).exp())
        } else {
            let decay = (1.0 - (-(s - s_peak) / 0.25).exp())
                / (1.0 - (-(1.0 - s_peak) / 0.25).exp());
            1.0 - (1.0 - sliding) * decay
        }
    }

    /// Tire-temperature mu factor (mirror of VehicleModel): 0.88 at -5 C,
    /// 0.94 at 5 C, 0.985 at 20 C, 1.0 at 40-80 C, 0.94 at 120 C.
    pub fn tire_temp_mu_factor(&self, temp_c: f64) -> f64 {
        let pts = [(-5.0, 0.88), (5.0, 0.94), (20.0, 0.985), (40.0, 1.0), (80.0, 1.0), (120.0, 0.94)];
        if temp_c <= pts[0].0 {
            return pts[0].1;
        }
        for i in 0..pts.len() - 1 {
            if temp_c <= pts[i + 1].0 {
                let f = (temp_c - pts[i].0) / (pts[i + 1].0 - pts[i].0);
                return pts[i].1 + (pts[i + 1].1 - pts[i].1) * f;
            }
        }
        pts[pts.len() - 1].1
    }

    /// Horne/NASA dynamic-hydroplaning speed, deep water: 6.35*sqrt(p_kPa).
    pub fn hydroplaning_speed_kmh(&self) -> f64 {
        6.35 * self.tire_pressure_kpa.sqrt()
    }

    /// Peak mu after speed / water-depth / tire-temperature factors.
    /// Mirror of VehicleModel._peak_mu. `mu_table` is the surface table
    /// value; wet table values are at the reference water depth.
    pub fn peak_mu(&self, mu_table: f64, wet: bool, speed_m_s: f64, water_depth_mm: f64, tire_temp_c: f64) -> f64 {
        let coeff = if wet { self.mu_speed_coeff_wet_per_m_s } else { self.mu_speed_coeff_dry_per_m_s };
        let mut mu = mu_table
            * (1.0 - coeff * (speed_m_s.abs() - self.mu_speed_reference_m_s).max(0.0)).clamp(0.8, 1.0);
        if wet {
            let h_ref = self.water_depth_reference_mm;
            if water_depth_mm > h_ref {
                let depth_factor = ((water_depth_mm - h_ref) / 2.5).clamp(0.0, 1.0);
                let v_ratio = speed_m_s.abs() * 3.6 / self.hydroplaning_speed_kmh();
                let lift = (v_ratio * v_ratio * depth_factor).clamp(0.0, 0.92);
                mu = mu * (1.0 - lift) + self.hydroplaning_mu_floor * lift;
            } else if water_depth_mm < h_ref {
                mu *= 1.0 + 0.12 * (h_ref - water_depth_mm) / h_ref;
            }
        }
        mu * self.tire_temp_mu_factor(tire_temp_c)
    }

    /// Load-weighted peak mu under longitudinal load transfer at a given
    /// longitudinal accel (negative = braking). Peak force ~ Fz^(1-exp),
    /// so transfer costs total grip: this is below the static mu.
    pub fn load_weighted_mu(&self, mu_peak: f64, accel_m_s2: f64) -> f64 {
        let weight = self.mass_kg * G;
        let b = self.wheelbase_m * self.front_weight_fraction;
        let a = self.wheelbase_m - b;
        let fz_f = (weight * b / self.wheelbase_m
            - self.mass_kg * accel_m_s2 * self.cg_height_m / self.wheelbase_m)
            .clamp(weight * 0.05, weight * 0.95);
        let fz_r = (weight * a / self.wheelbase_m
            + self.mass_kg * accel_m_s2 * self.cg_height_m / self.wheelbase_m)
            .clamp(weight * 0.05, weight * 0.95);
        let e = self.tire_load_sensitivity_exponent;
        let mu_f = mu_peak * (fz_f / (weight * b / self.wheelbase_m)).powf(-e);
        let mu_r = mu_peak * (fz_r / (weight * a / self.wheelbase_m)).powf(-e);
        (mu_f * fz_f + mu_r * fz_r) / weight
    }

    /// Straight-line full-brake stopping simulation mirroring the GDScript
    /// longitudinal branch: pedal preset at full travel, pressure lag,
    /// slip/ABS/locked logic, load-weighted mu, rolling + aero drag,
    /// low-speed taper, dt = 1/60. `demand_cap_m_s2` is the pedal-demand
    /// saturation (7.5 in the car); a locked-wheel comparison on dry
    /// asphalt needs a higher cap (driver over-presses a pre-ABS car),
    /// because 7.5 sits below dry peak mu*g and cannot lock the wheels.
    /// Returns (distance_m, time_s).
    pub fn stopping_sim(&self, speed_kmh: f64, wet: bool, abs_enabled: bool, demand_cap_m_s2: f64, water_depth_mm: f64, tire_temp_c: f64) -> (f64, f64) {
        let mu_table = if wet { self.mu_wet_asphalt } else { self.mu_dry_asphalt };
        let dt = 1.0 / 60.0;
        let mut speed = speed_kmh / 3.6;
        let mut dist = 0.0;
        let mut t = 0.0;
        let mut pressure = 0.0;
        let mut last_accel = 0.0;
        let mut abs_phase = 0.0;
        let mut brake_temp_c = 80.0;
        while speed.abs() > 0.03 && t < 30.0 {
            pressure += (1.0 - pressure) * (1.0 - (-dt / self.brake_pressure_lag_tau_s).exp());
            let mut pedal = pressure;
            if pedal < 0.85 && speed.abs() < 1.5 {
                pedal *= 0.35 + 0.65 * (speed.abs() / 1.5).clamp(0.0, 1.0);
            }
            let mu_peak = self.peak_mu(mu_table, wet, speed, water_depth_mm, tire_temp_c);
            let mu_long = self.load_weighted_mu(mu_peak, last_accel);
            let circle = mu_long * self.mass_kg * G;
            // Brake fade (lumped temp, same constants as GDScript/JSON):
            // a 100 km/h stop heats past the 250 C fade onset.
            let fade_min = self.brake_fade_min_effectiveness;
            let fade = (1.0 - (1.0 - fade_min) * ((brake_temp_c - self.brake_fade_start_c) / (self.brake_fade_full_c - self.brake_fade_start_c)).clamp(0.0, 1.0)).clamp(fade_min, 1.0);
            let demand = demand_cap_m_s2 * fade * pedal * self.mass_kg;
            let brake_fx = if demand <= circle {
                demand
            } else if abs_enabled {
                let sliding = if wet { self.sliding_mu_ratio_wet } else { self.sliding_mu_ratio_dry };
                let eff_mean = if wet { self.abs_efficiency_wet } else { self.abs_efficiency_dry };
                abs_phase += dt;
                let cycle = (std::f64::consts::TAU * self.abs_cycle_frequency_hz * abs_phase).sin();
                let eff = eff_mean + self.abs_cycle_amplitude * cycle;
                let x = ((speed.abs() - self.abs_cutout_low_m_s)
                    / (self.abs_cutout_high_m_s - self.abs_cutout_low_m_s)).clamp(0.0, 1.0);
                let cutout = x * x * (3.0 - 2.0 * x); // smoothstep
                circle * (sliding + (eff - sliding) * cutout)
            } else {
                let sliding = if wet { self.sliding_mu_ratio_wet } else { self.sliding_mu_ratio_dry };
                circle * sliding
            };
            brake_temp_c += brake_fx * speed.abs() * dt / self.brake_thermal_capacity_j_per_k;
            brake_temp_c += (30.0 - brake_temp_c) * (1.0 - (-dt / 300.0).exp());
            let mut fx = -brake_fx;
            if speed.abs() > 0.01 {
                fx += -self.rolling_resistance_coeff * self.mass_kg * G
                    - 0.5 * self.air_density_kg_m3 * self.drag_area_m2 * speed * speed.abs();
            }
            fx = fx.clamp(-circle, circle);
            let accel = fx / self.mass_kg;
            if speed.abs() < accel.abs() * dt && pressure > 0.5 {
                // GDScript zero-crossing guard (brake_pedal preset = 1):
                // speed is zeroed and no distance is added that step.
                t += dt;
                break;
            }
            speed += accel * dt;
            if speed < 0.0 {
                speed = 0.0;
            }
            dist += speed * dt;
            last_accel = accel;
            t += dt;
        }
        (dist, t)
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
