// SPDX-License-Identifier: GPL-3.0-or-later
//! Töne der Oberfläche: Klicks, Funk, Meldungen, Sieg und Niederlage.

use std::f32::consts::TAU;

use crate::battle::metal;
use crate::dsp::*;

/// Weicher Glockenton.
fn bell(pitch: f32, length: f32) -> Vec<f32> {
    times(length * 5.0)
        .map(|t| {
            let upper = sine(t, pitch * 2.0) * 0.3 * decay(t, length * 0.5)
                + sine(t, pitch * 3.01) * 0.12 * decay(t, length * 0.25);
            (sine(t, pitch) + upper) * hit(t, 0.004, length)
        })
        .collect()
}

/// Kurzer Ton mit geraden Flanken, `edge` von 0 (Sinus) bis etwa 4 (fast Rechteck).
fn beep(pitch: f32, seconds: f32, edge: f32) -> Vec<f32> {
    times(seconds)
        .map(|t| {
            let ends = (t / 0.004).min((seconds - t) / 0.008).clamp(0.0, 1.0);
            (sine(t, pitch) * (1.0 + edge)).tanh() * ends
        })
        .collect()
}

/// Rauschen, mit dem ein Funkgerät öffnet und schließt.
fn squelch(rng: &mut Rng, seconds: f32) -> Vec<f32> {
    let mut filter = Filter::default();
    times(seconds)
        .map(|t| filter.step(rng.white(), 1900.0, 1.2).band * hit(t, 0.002, seconds * 0.4) * 1.4)
        .collect()
}

fn click() -> Vec<f32> {
    let mut rng = Rng::new(31);
    let mut filter = Filter::default();
    times(0.09)
        .map(|t| {
            let tap = filter.step(rng.white(), 3000.0, 1.0).band * hit(t, 0.0004, 0.003);
            tap + sine(t, 1250.0) * hit(t, 0.001, 0.009) * 0.5
                + sine(t, 310.0) * hit(t, 0.001, 0.012) * 0.5
        })
        .collect()
}

fn select() -> Vec<f32> {
    let mut rng = Rng::new(32);
    let mut sound = vec![0.0; samples(0.22)];
    add(&mut sound, &squelch(&mut rng, 0.07), 0.0, 0.5);
    add(&mut sound, &beep(1040.0, 0.05, 0.3), 0.03, 0.55);
    sound
}

fn order(seed: u32, pitch: f32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(0.34)];
    add(&mut sound, &squelch(&mut rng, 0.06), 0.0, 0.45);
    add(&mut sound, &beep(pitch, 0.045, 0.4), 0.05, 0.5);
    add(&mut sound, &beep(pitch * 1.335, 0.055, 0.4), 0.12, 0.55);
    add(&mut sound, &squelch(&mut rng, 0.1), 0.19, 0.5);
    sound
}

fn deny() -> Vec<f32> {
    let mut sound = vec![0.0; samples(0.32)];
    add(&mut sound, &beep(196.0, 0.09, 2.5), 0.0, 0.7);
    add(&mut sound, &beep(165.0, 0.13, 2.5), 0.12, 0.7);
    low_pass(&mut sound, 1800.0);
    sound
}

/// Bauplatz festgelegt: dumpfer Stoß und Eisen.
fn place() -> Vec<f32> {
    let mut rng = Rng::new(35);
    let mut filter = Filter::default();
    let mut sound: Vec<f32> = times(0.6)
        .map(|t| {
            filter.step(rng.white(), 420.0, 0.8).low * hit(t, 0.002, 0.05) * 1.8
                + sine(t, 82.0) * hit(t, 0.002, 0.07)
        })
        .collect();
    add(&mut sound, &metal(&mut rng, 540.0, 0.06), 0.05, 0.3);
    add(&mut sound, &metal(&mut rng, 610.0, 0.05), 0.13, 0.18);
    fade_out(&mut sound, 0.2);
    sound
}

/// Mehrere Glockentöne nacheinander: Tonhöhe, Beginn, Stärke.
fn chime(notes: &[(f32, f32, f32)], length: f32, seconds: f32) -> Vec<f32> {
    let mut sound = vec![0.0; samples(seconds)];
    for (pitch, at, gain) in notes {
        add(&mut sound, &bell(*pitch, length), *at, *gain);
    }
    reverb(&mut sound, 0.35, 0.72);
    fade_out(&mut sound, seconds * 0.3);
    sound
}

fn alarm() -> Vec<f32> {
    let mut sound = vec![0.0; samples(1.3)];
    for i in 0..3 {
        let at = i as f32 * 0.3;
        add(&mut sound, &beep(932.0, 0.12, 1.4), at, 0.6);
        add(&mut sound, &beep(699.0, 0.12, 1.4), at + 0.13, 0.6);
    }
    low_pass(&mut sound, 3600.0);
    reverb(&mut sound, 0.25, 0.7);
    fade_out(&mut sound, 0.3);
    sound
}

/// Sirene, die einmal an- und abschwillt.
fn siren() -> Vec<f32> {
    let seconds = 3.6;
    let mut phase = 0.0;
    let mut horn = Filter::default();
    let mut sound: Vec<f32> = times(seconds)
        .map(|t| {
            let rise = (1.0 - (-t / 0.7).exp())
                * if t > 1.9 {
                    (-(t - 1.9) / 1.1).exp()
                } else {
                    1.0
                };
            phase += (180.0 + 470.0 * rise) / RATE;
            let tone = ((phase * TAU).sin() * 2.2).tanh() + 0.35 * (phase * 2.0 * TAU).sin();
            horn.step(tone, 1100.0, 1.0).band * (t / 0.15).min(1.0) * (0.25 + 0.75 * rise)
        })
        .collect();
    reverb(&mut sound, 0.5, 0.8);
    fade_out(&mut sound, 0.9);
    sound
}

/// Bläsersatz: gestapelte Sägezähne, die sich beim Anblasen öffnen.
fn brass(pitches: &[f32], seconds: f32, bright: f32) -> Vec<f32> {
    let mut filter = Filter::default();
    let voices: Vec<f32> = pitches
        .iter()
        .flat_map(|p| [p * 0.997, p * 1.004])
        .collect();
    let mut phases = vec![0.0_f32; voices.len()];
    times(seconds)
        .map(|t| {
            let mut sum = 0.0;
            for (phase, pitch) in phases.iter_mut().zip(&voices) {
                *phase = (*phase + pitch / RATE).fract();
                sum += *phase * 2.0 - 1.0;
            }
            let swell = (t / 0.09).min(1.0) * ((seconds - t) / 0.25).clamp(0.0, 1.0);
            filter
                .step(
                    sum / voices.len() as f32,
                    250.0 + bright * swell * decay(t, 1.6),
                    0.8,
                )
                .low
                * swell
        })
        .collect()
}

fn drum(rng: &mut Rng) -> Vec<f32> {
    let mut filter = Filter::default();
    let mut phase = 0.0;
    times(1.1)
        .map(|t| {
            phase += (52.0 + 60.0 * decay(t, 0.03)) / RATE;
            sine(phase, 1.0) * hit(t, 0.002, 0.26)
                + filter.step(rng.white(), 700.0, 0.7).low * hit(t, 0.001, 0.03)
        })
        .collect()
}

/// Akkorde nacheinander: Beginn, Dauer, Tonhöhen. Jeder beginnt mit einem Paukenschlag.
fn fanfare(chords: &[(f32, f32, &[f32])], seconds: f32, bright: f32) -> Vec<f32> {
    let mut rng = Rng::new(39);
    let mut sound = vec![0.0; samples(seconds)];
    for (at, length, pitches) in chords {
        add(&mut sound, &brass(pitches, *length, bright), *at, 0.8);
        add(&mut sound, &drum(&mut rng), *at, 0.5);
    }
    reverb(&mut sound, 0.6, 0.84);
    fade_out(&mut sound, 1.2);
    sound
}

pub fn all() -> Vec<(String, Vec<f32>)> {
    let sounds = [
        ("click", click()),
        ("select", select()),
        ("order_1", order(33, 980.0)),
        ("order_2", order(34, 880.0)),
        ("order_3", order(36, 1100.0)),
        ("deny", deny()),
        ("place", place()),
        (
            "done",
            chime(&[(659.3, 0.0, 0.6), (987.8, 0.11, 0.6)], 0.16, 1.1),
        ),
        (
            "lost",
            chime(&[(311.1, 0.0, 0.7), (233.1, 0.15, 0.7)], 0.17, 1.2),
        ),
        (
            "promoted",
            chime(
                &[
                    (523.3, 0.0, 0.5),
                    (659.3, 0.08, 0.5),
                    (784.0, 0.16, 0.5),
                    (1046.5, 0.24, 0.6),
                ],
                0.22,
                1.6,
            ),
        ),
        ("alarm", alarm()),
        ("siren", siren()),
        // D-Dur: Tonika, Subdominante, Dominante, Tonika
        (
            "victory",
            fanfare(
                &[
                    (0.0, 0.7, &[146.8, 293.7, 370.0, 440.0]),
                    (0.7, 0.5, &[196.0, 293.7, 392.0, 493.9]),
                    (1.2, 0.5, &[220.0, 329.6, 440.0, 554.4]),
                    (1.7, 2.2, &[146.8, 293.7, 440.0, 587.3, 740.0]),
                ],
                5.0,
                2600.0,
            ),
        ),
        // d-Moll, abwärts
        (
            "defeat",
            fanfare(
                &[
                    (0.0, 0.95, &[146.8, 220.0, 349.2, 440.0]),
                    (0.95, 0.95, &[116.5, 233.1, 293.7, 349.2]),
                    (1.9, 2.4, &[73.4, 146.8, 174.6, 220.0]),
                ],
                5.2,
                1100.0,
            ),
        ),
    ];
    sounds
        .into_iter()
        .map(|(name, sound)| (name.into(), sound))
        .collect()
}
