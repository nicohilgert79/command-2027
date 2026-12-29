// SPDX-License-Identifier: GPL-3.0-or-later
//! Festkomma-Mathematik. Alle Längen sind Meter, alle Geschwindigkeiten Meter pro Tick.

use serde::{Deserialize, Serialize};

use std::ops::{Add, AddAssign, Div, Mul, Neg, Sub, SubAssign};

/// Festkommazahl mit 32 Bit vor und 32 Bit nach dem Komma.
pub type Fx = fixed::types::I32F32;

/// Dieser Anteil von `value`, in Prozent.
pub fn percent(value: Fx, percent: i32) -> Fx {
    value * i64::from(percent) / 100
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Vec2 {
    pub x: Fx,
    pub y: Fx,
}

impl Vec2 {
    pub const ZERO: Self = Self {
        x: Fx::ZERO,
        y: Fx::ZERO,
    };

    pub fn new(x: Fx, y: Fx) -> Self {
        Self { x, y }
    }

    pub fn from_metres(x: i32, y: i32) -> Self {
        Self::new(Fx::from_num(x), Fx::from_num(y))
    }

    /// Quadrat der Länge in 2⁻⁶⁴ m². Exakt und ohne Überlauf, daher ideal zum Vergleichen.
    pub fn length_sq_raw(self) -> u128 {
        let square = |v: Fx| u128::from(v.to_bits().unsigned_abs()).pow(2);
        square(self.x) + square(self.y)
    }

    pub fn length(self) -> Fx {
        Fx::from_bits(self.length_sq_raw().isqrt() as i64)
    }

    pub fn is_within(self, other: Self, range: Fx) -> bool {
        (self - other).length_sq_raw() <= u128::from(range.to_bits().unsigned_abs()).pow(2)
    }

    /// Um 90° gedrehter Vektor.
    pub fn perp(self) -> Self {
        Self::new(-self.y, self.x)
    }

    /// Richtung des Vektors, 0 zeigt entlang +x.
    pub fn angle(self) -> Angle {
        // Mit 32 zusätzlichen Nachkommabits bleiben auch sehr kurze Vektoren genau.
        let mut x = i128::from(self.x.to_bits()) << 32;
        let mut y = i128::from(self.y.to_bits()) << 32;
        let mut z = 0_u32;
        if x < 0 {
            (x, y, z) = (-x, -y, 1 << 31);
        }
        for (i, step) in CORDIC_ATAN.iter().enumerate() {
            if y > 0 {
                (x, y, z) = (x + (y >> i), y - (x >> i), z.wrapping_add(*step));
            } else if y < 0 {
                (x, y, z) = (x - (y >> i), y + (x >> i), z.wrapping_sub(*step));
            } else {
                break;
            }
        }
        Angle(z)
    }
}

impl Add for Vec2 {
    type Output = Self;
    fn add(self, o: Self) -> Self {
        Self::new(self.x + o.x, self.y + o.y)
    }
}

impl Sub for Vec2 {
    type Output = Self;
    fn sub(self, o: Self) -> Self {
        Self::new(self.x - o.x, self.y - o.y)
    }
}

impl Neg for Vec2 {
    type Output = Self;
    fn neg(self) -> Self {
        Self::new(-self.x, -self.y)
    }
}

impl Mul<Fx> for Vec2 {
    type Output = Self;
    fn mul(self, k: Fx) -> Self {
        Self::new(self.x * k, self.y * k)
    }
}

impl Div<Fx> for Vec2 {
    type Output = Self;
    fn div(self, k: Fx) -> Self {
        Self::new(self.x / k, self.y / k)
    }
}

impl AddAssign for Vec2 {
    fn add_assign(&mut self, o: Self) {
        *self = *self + o;
    }
}

impl SubAssign for Vec2 {
    fn sub_assign(&mut self, o: Self) {
        *self = *self - o;
    }
}

/// Winkel als Bruchteil einer Umdrehung: 2³² entspricht 360°. Der Überlauf ist gewollt.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Angle(pub u32);

/// atan(2⁻ⁱ) in der Einheit von [`Angle`].
const CORDIC_ATAN: [u32; 32] = [
    536_870_912,
    316_933_406,
    167_458_907,
    85_004_756,
    42_667_331,
    21_354_465,
    10_679_838,
    5_340_245,
    2_670_163,
    1_335_087,
    667_544,
    333_772,
    166_886,
    83_443,
    41_722,
    20_861,
    10_430,
    5_215,
    2_608,
    1_304,
    652,
    326,
    163,
    81,
    41,
    20,
    10,
    5,
    3,
    1,
    1,
    0,
];

/// Kehrwert der CORDIC-Verstärkung, skaliert mit 2³².
const CORDIC_GAIN: i64 = 2_608_131_496;

impl Angle {
    pub const fn from_degrees(degrees: u32) -> Self {
        Self((((degrees as u64) << 32) / 360) as u32)
    }

    /// Einheitsvektor in Richtung des Winkels.
    pub fn unit(self) -> Vec2 {
        const QUARTER: i64 = 1 << 30;
        let mut z = i64::from(self.0 as i32);
        let flip = !(-QUARTER..=QUARTER).contains(&z);
        if flip {
            z = i64::from(self.0.wrapping_add(1 << 31) as i32);
        }
        let (mut x, mut y) = (CORDIC_GAIN, 0_i64);
        for (i, step) in CORDIC_ATAN.iter().enumerate() {
            if z >= 0 {
                (x, y, z) = (x - (y >> i), y + (x >> i), z - i64::from(*step));
            } else {
                (x, y, z) = (x + (y >> i), y - (x >> i), z + i64::from(*step));
            }
        }
        let unit = Vec2::new(Fx::from_bits(x), Fx::from_bits(y));
        if flip { -unit } else { unit }
    }

    /// Betrag des kleineren Winkels zwischen beiden Richtungen.
    pub fn distance(self, other: Self) -> u32 {
        (other.0.wrapping_sub(self.0) as i32).unsigned_abs()
    }

    /// Dreht um höchstens `max_step` auf `goal` zu und liefert die verbleibende Abweichung.
    pub fn turn_towards(&mut self, goal: Self, max_step: u32) -> u32 {
        let diff = goal.0.wrapping_sub(self.0) as i32;
        if diff.unsigned_abs() <= max_step {
            *self = goal;
            return 0;
        }
        self.0 = if diff > 0 {
            self.0.wrapping_add(max_step)
        } else {
            self.0.wrapping_sub(max_step)
        };
        self.distance(goal)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn close(a: Fx, b: Fx) -> bool {
        (a - b).abs() < Fx::from_num(1) / 100_000
    }

    #[test]
    fn length_is_exact_for_pythagorean_triples() {
        assert_eq!(Vec2::from_metres(3, 4).length(), 5);
        assert_eq!(Vec2::from_metres(-5000, 12000).length(), 13000);
    }

    #[test]
    fn unit_vectors_point_in_the_right_direction() {
        for (degrees, x, y) in [(0, 1, 0), (90, 0, 1), (180, -1, 0), (270, 0, -1)] {
            let unit = Angle::from_degrees(degrees).unit();
            assert!(close(unit.x, Fx::from_num(x)), "{degrees}°: {unit:?}");
            assert!(close(unit.y, Fx::from_num(y)), "{degrees}°: {unit:?}");
        }
    }

    #[test]
    fn angle_and_unit_are_inverse() {
        for degrees in 0..360 {
            let angle = Angle::from_degrees(degrees);
            let back = (angle.unit() * Fx::from_num(37)).angle();
            assert!(
                angle.distance(back) < 200,
                "{degrees}°: {angle:?} != {back:?}"
            );
        }
    }

    #[test]
    fn turning_takes_the_short_way() {
        let mut angle = Angle::from_degrees(350);
        angle.turn_towards(Angle::from_degrees(10), Angle::from_degrees(5).0);
        assert!(angle.distance(Angle::from_degrees(355)) < 10);
        assert_eq!(angle.turn_towards(Angle::from_degrees(10), 1 << 30), 0);
        assert_eq!(angle, Angle::from_degrees(10));
    }
}
