// SPDX-License-Identifier: GPL-3.0-or-later
//! Bausteine: Rauschen, Filter, Hüllkurven und die Ausgabe als WAV.

use std::f32::consts::{FRAC_PI_2, PI, TAU};
use std::fs;
use std::path::Path;

pub const RATE: f32 = 32000.0;

pub fn samples(seconds: f32) -> usize {
    (seconds * RATE) as usize
}

/// Zeitpunkte aller Abtastwerte einer Länge.
pub fn times(seconds: f32) -> impl Iterator<Item = f32> {
    (0..samples(seconds)).map(|i| i as f32 / RATE)
}

/// Abklingen auf 1/e nach `length` Sekunden, vor `t = 0` still.
pub fn decay(t: f32, length: f32) -> f32 {
    if t < 0.0 { 0.0 } else { (-t / length).exp() }
}

/// Wie [`decay`], aber mit weichem Einsatz über `attack` Sekunden.
pub fn hit(t: f32, attack: f32, length: f32) -> f32 {
    decay(t, length) * (t / attack).clamp(0.0, 1.0)
}

pub struct Rng(u32);

impl Rng {
    pub fn new(seed: u32) -> Self {
        Self(seed.wrapping_mul(0x9E37_79B9) | 1)
    }

    fn next(&mut self) -> u32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0
    }

    /// Weißes Rauschen von -1 bis 1.
    pub fn white(&mut self) -> f32 {
        self.next() as f32 / (u32::MAX / 2) as f32 - 1.0
    }

    pub fn range(&mut self, from: f32, to: f32) -> f32 {
        from + (to - from) * (self.white() * 0.5 + 0.5)
    }
}

/// Zustandsvariables Filter, dessen Frequenz sich bei jedem Abtastwert ändern darf.
#[derive(Clone, Copy, Default)]
pub struct Filter(f32, f32);

pub struct Bands {
    pub low: f32,
    pub band: f32,
    pub high: f32,
}

impl Filter {
    pub fn step(&mut self, input: f32, cutoff: f32, sharpness: f32) -> Bands {
        let g = (PI * cutoff.clamp(8.0, RATE * 0.45) / RATE).tan();
        let k = 1.0 / sharpness;
        let a = 1.0 / (1.0 + g * (g + k));
        let v3 = input - self.1;
        let band = a * self.0 + a * g * v3;
        let low = self.1 + g * band;
        self.0 = 2.0 * band - self.0;
        self.1 = 2.0 * low - self.1;
        Bands {
            low,
            band: band * k,
            high: input - k * band - low,
        }
    }
}

pub fn low_pass(sound: &mut [f32], cutoff: f32) {
    let mut filter = Filter::default();
    for value in sound {
        *value = filter.step(*value, cutoff, 0.7).low;
    }
}

pub fn high_pass(sound: &mut [f32], cutoff: f32) {
    let mut filter = Filter::default();
    for value in sound {
        *value = filter.step(*value, cutoff, 0.7).high;
    }
}

pub fn drive(sound: &mut [f32], amount: f32) {
    for value in sound {
        *value = (*value * amount).tanh();
    }
}

pub fn scale_to(sound: &mut [f32], peak: f32) {
    let most = sound.iter().fold(1e-9_f32, |m, v| m.max(v.abs()));
    for value in sound {
        *value *= peak / most;
    }
}

/// Mischt `part` ab der Sekunde `at` hinzu. Was über das Ende reicht, entfällt.
pub fn add(sound: &mut [f32], part: &[f32], at: f32, gain: f32) {
    for (to, from) in sound.iter_mut().skip(samples(at)).zip(part) {
        *to += from * gain;
    }
}

/// Mischt `part` in eine Schleife. Was über das Ende reicht, kommt an den Anfang.
pub fn add_wrapped(sound: &mut [f32], part: &[f32], at: f32, gain: f32) {
    let length = sound.len();
    for (i, value) in part.iter().enumerate() {
        sound[(samples(at) + i) % length] += value * gain;
    }
}

/// Fügt gedämpfte Echos hinzu, wie sie von Waldrändern und Hängen zurückkommen.
pub fn echo(sound: &mut [f32], rng: &mut Rng, amount: f32) {
    let dry = sound.to_vec();
    let mut far = dry.clone();
    low_pass(&mut far, 700.0);
    for (from, to, gain) in [
        (0.09, 0.14, 0.5),
        (0.2, 0.3, 0.36),
        (0.38, 0.5, 0.26),
        (0.6, 0.8, 0.17),
    ] {
        add(sound, &far, rng.range(from, to), gain * amount);
    }
}

/// Nachhall im Freien: viele Rückwürfe von Boden, Bäumen und Hängen, die immer dichter und dumpfer werden.
/// `seconds` ist die Dauer, bis sie verklungen sind.
pub fn outdoors(sound: &mut [f32], rng: &mut Rng, amount: f32, seconds: f32) {
    const RETURNS: usize = 150;
    let dry = sound.to_vec();
    let duller = |cutoff: f32| {
        let mut copy = dry.clone();
        low_pass(&mut copy, cutoff);
        copy
    };
    let bands = [
        (0.06, duller(2400.0)),
        (0.2, duller(1200.0)),
        (0.55, duller(600.0)),
        (f32::INFINITY, duller(300.0)),
    ];
    for _ in 0..RETURNS {
        let at = 0.004 + rng.range(0.0, 1.0).powf(1.7) * seconds;
        let sign = if rng.white() < 0.0 { -1.0 } else { 1.0 };
        let gain = sign * rng.range(0.3, 1.0) * decay(at, seconds * 0.3) * amount * 0.2;
        let (_, part) = bands
            .iter()
            .find(|(end, _)| at < *end)
            .expect("letztes Band endet nie");
        add(sound, part, at, gain);
    }
}

/// Kleiner Hallraum aus vier Kammfiltern und zwei Allpässen.
pub fn reverb(sound: &mut [f32], amount: f32, feedback: f32) {
    let mut wet = vec![0.0; sound.len()];
    for delay in [1187_usize, 1289, 1423, 1553] {
        let mut line = vec![0.0; delay];
        let mut damped = 0.0;
        for (i, value) in sound.iter().enumerate() {
            let out = line[i % delay];
            damped += (out - damped) * 0.45;
            line[i % delay] = value + damped * feedback;
            wet[i] += out * 0.25;
        }
    }
    for delay in [241_usize, 83] {
        let mut line = vec![0.0; delay];
        for (i, value) in wet.iter_mut().enumerate() {
            let old = line[i % delay];
            let input = *value + old * 0.6;
            line[i % delay] = input;
            *value = old - input * 0.6;
        }
    }
    for (to, from) in sound.iter_mut().zip(wet) {
        *to += from * amount;
    }
}

/// Blendet die letzten `seconds` Sekunden aus.
pub fn fade_out(sound: &mut [f32], seconds: f32) {
    let count = samples(seconds).min(sound.len());
    let start = sound.len() - count;
    for (i, value) in sound[start..].iter_mut().enumerate() {
        *value *= (FRAC_PI_2 * i as f32 / count as f32).cos();
    }
}

/// Macht aus Rauschen eine Schleife: Der Überhang geht am Anfang in den Klang über.
pub fn close_loop(mut sound: Vec<f32>, length: usize) -> Vec<f32> {
    let overlap = sound.len() - length;
    let tail = sound.split_off(length);
    for (i, old) in tail.into_iter().enumerate() {
        let share = FRAC_PI_2 * i as f32 / overlap as f32;
        sound[i] = sound[i] * share.sin() + old * share.cos();
    }
    sound
}

/// Filtert eine Schleife, ohne dass an der Naht ein Knacken entsteht.
pub fn low_pass_loop(sound: &mut [f32], cutoff: f32) {
    let mut filter = Filter::default();
    for value in sound.iter() {
        filter.step(*value, cutoff, 0.7);
    }
    for value in sound {
        *value = filter.step(*value, cutoff, 0.7).low;
    }
}

pub fn sine(t: f32, frequency: f32) -> f32 {
    (TAU * frequency * t).sin()
}

/// Schreibt 16 Bit mono. Schleifen bekommen einen `smpl`-Abschnitt, den Godot beim Import liest.
pub fn write(path: &Path, sound: &[f32], is_loop: bool) {
    let mut data = Vec::new();
    for value in sound {
        let value = (value.clamp(-1.0, 1.0) * 32767.0).round() as i16;
        data.extend(value.to_le_bytes());
    }
    let mut extra = Vec::new();
    if is_loop {
        let last = sound.len() as u32 - 1;
        let period = (1e9 / RATE) as u32;
        extra.extend(b"smpl");
        extra.extend(60_u32.to_le_bytes());
        // Hersteller, Gerät, Abtastdauer, Grundton, Feinstimmung, Zeitcode (2), Schleifen, Rest;
        // dann die Schleife: Kennung, Art, Anfang, Ende, Bruchteil, Wiederholungen
        for value in [0, 0, period, 60, 0, 0, 0, 1, 0, 0, 0, 0, last, 0, 0] {
            extra.extend(u32::to_le_bytes(value));
        }
    }
    let mut file = Vec::new();
    file.extend(b"RIFF");
    file.extend((36 + data.len() as u32 + extra.len() as u32).to_le_bytes());
    file.extend(b"WAVEfmt ");
    file.extend(16_u32.to_le_bytes());
    file.extend(1_u16.to_le_bytes());
    file.extend(1_u16.to_le_bytes());
    file.extend((RATE as u32).to_le_bytes());
    file.extend((RATE as u32 * 2).to_le_bytes());
    file.extend(2_u16.to_le_bytes());
    file.extend(16_u16.to_le_bytes());
    file.extend(b"data");
    file.extend((data.len() as u32).to_le_bytes());
    file.extend(data);
    file.extend(extra);
    fs::write(path, file).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
}
