// SPDX-License-Identifier: GPL-3.0-or-later
//! Zufallszahlen der Simulation (SplitMix64). Der Zustand ist Teil der Prüfsumme.

use serde::{Deserialize, Serialize};

use crate::num::{Angle, Fx};

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Self(seed)
    }

    pub fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    /// Gleichverteilte Zahl in `0..end`.
    pub fn below(&mut self, end: u32) -> u32 {
        ((u64::from(self.next_u64() as u32) * u64::from(end)) >> 32) as u32
    }

    /// Zahl in `0..1`.
    pub fn fraction(&mut self) -> Fx {
        Fx::from_bits(i64::from(self.next_u64() as u32))
    }

    pub fn angle(&mut self) -> Angle {
        Angle(self.next_u64() as u32)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn values_stay_in_range_and_repeat_for_the_same_seed() {
        let (mut a, mut b) = (Rng::new(7), Rng::new(7));
        for _ in 0..1000 {
            let value = a.below(6);
            assert!(value < 6);
            assert_eq!(value, b.below(6));
            assert!(a.fraction() < 1);
            b.fraction();
        }
    }
}
