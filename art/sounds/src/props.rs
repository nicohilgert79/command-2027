// SPDX-License-Identifier: GPL-3.0-or-later
//! Autos, Strommasten und anderer Kleinkram, der im Weg steht.

use std::f32::consts::TAU;

use crate::battle::{buckle, debris, metal};
use crate::dsp::*;

/// Rauschen, das von `from` nach `to` Hertz wandert.
fn sweep(rng: &mut Rng, seconds: f32, from: f32, to: f32, attack: f32, length: f32) -> Vec<f32> {
    let mut filter = Filter::default();
    times(seconds)
        .map(|t| {
            let cutoff = to + (from - to) * decay(t, length);
            filter.step(rng.white(), cutoff, 1.1).band * hit(t, attack, length)
        })
        .collect()
}

/// Tiefer, kurzer Stoß.
fn thud(pitch: f32, length: f32) -> Vec<f32> {
    let mut phase = 0.0;
    times(length * 5.0)
        .map(|t| {
            phase += pitch * (1.0 + decay(t, 0.02)) / RATE;
            (phase * TAU).sin() * hit(t, 0.002, length)
        })
        .collect()
}

/// Ein Auto wird platt gewalzt: Erst gibt das Dach nach, dann knickt in vielen kleinen Rucken der Rest, der
/// Rahmen ächzt, und ein Reifen platzt.
fn crush(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let seconds = 1.7;
    let mut sound = vec![0.0; samples(seconds)];
    // Dumpfes Mahlen unter der Kette
    let (mut deep, mut grit) = (Filter::default(), 0.0);
    let grind: Vec<f32> = times(seconds)
        .map(|t| {
            if rng.white() > 0.985 {
                grit = rng.range(0.5, 1.6);
            }
            grit *= 0.9975;
            let force = (t / 0.04).min(1.0) * decay((t - 0.25).max(0.0), 0.35);
            deep.step(rng.white(), 420.0, 0.8).low * (0.35 + grit) * force * 1.6
        })
        .collect();
    add(&mut sound, &grind, 0.0, 1.0);
    for i in 0..38 {
        let share = i as f32 / 38.0;
        let at = share.powf(1.5) * 0.95 + rng.range(0.0, 0.05);
        let tone = rng.range(150.0_f32.ln(), 620.0_f32.ln()).exp();
        let length = rng.range(0.012, 0.05);
        let dent = buckle(&mut rng, tone, length);
        add(
            &mut sound,
            &dent,
            at,
            rng.range(0.35, 1.0) * (1.0 - share * 0.6),
        );
    }
    // Der Rahmen ruckt und ächzt: viele kleine Stöße hintereinander.
    let mut at = 0.12;
    let hollow = rng.range(210.0, 290.0);
    while at < 0.75 {
        let push = buckle(&mut rng, hollow * (1.0 + at * 0.4), 0.009);
        add(&mut sound, &push, at, 0.5);
        at += rng.range(0.014, 0.024) * (1.0 + at);
    }
    for (at, pitch, gain) in [(0.0, 74.0, 1.3), (0.11, 58.0, 1.0), (0.38, 66.0, 0.7)] {
        add(&mut sound, &thud(pitch, 0.11), at, gain);
    }
    // Reifen: Knall und ausströmende Luft
    let burst = rng.range(0.3, 0.5);
    add(
        &mut sound,
        &sweep(&mut rng, 0.1, 1600.0, 300.0, 0.0008, 0.018),
        burst,
        1.6,
    );
    add(
        &mut sound,
        &sweep(&mut rng, 0.6, 2600.0, 1500.0, 0.01, 0.16),
        burst,
        0.22,
    );
    drive(&mut sound, 1.2);
    outdoors(&mut sound, &mut rng, 0.35, 0.5);
    high_pass(&mut sound, 32.0);
    fade_out(&mut sound, 0.5);
    sound
}

fn glass(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = debris(seed + 3, 0.95, 0.01, 0.14, 60, (3200.0, 9500.0));
    for _ in 0..14 {
        let pitch = rng.range(2600.0, 7200.0);
        let length = rng.range(0.012, 0.05);
        let shard: Vec<f32> = times(length * 5.0)
            .map(|t| sine(t, pitch) * hit(t, 0.0005, length))
            .collect();
        let at = -rng.range(0.03, 1.0).ln() * 0.13;
        add(&mut sound, &shard, at, rng.range(0.05, 0.22));
    }
    fade_out(&mut sound, 0.3);
    sound
}

/// Hupenton mit Obertönen, `pitch` je Zeitpunkt.
fn honk(seconds: f32, pitch: impl Fn(f32) -> f32) -> Vec<f32> {
    let mut phase = 0.0;
    let mut horn = Filter::default();
    times(seconds)
        .map(|t| {
            phase += pitch(t) / RATE;
            let tone = ((phase * TAU).sin() * 3.0).tanh() + 0.4 * (phase * 3.0 * TAU).sin();
            horn.step(tone, 2100.0, 0.8).band
        })
        .collect()
}

/// Autoalarm als Schleife: erst Wechselton, dann viermal hochgezogen.
fn car_alarm() -> Vec<f32> {
    let mut sound = vec![0.0; samples(2.4)];
    for i in 0..8 {
        let pitch = if i % 2 == 0 { 960.0 } else { 1240.0 };
        let mut note = honk(0.145, |_| pitch);
        for (j, value) in note.iter_mut().enumerate() {
            let t = j as f32 / RATE;
            *value *= (t / 0.004).min((0.145 - t) / 0.006).clamp(0.0, 1.0);
        }
        add(&mut sound, &note, i as f32 * 0.15, 0.6);
    }
    for i in 0..4 {
        let mut note = honk(0.27, |t| 700.0 + 3600.0 * t);
        for (j, value) in note.iter_mut().enumerate() {
            let t = j as f32 / RATE;
            *value *= (t / 0.01).min((0.27 - t) / 0.02).clamp(0.0, 1.0);
        }
        add(&mut sound, &note, 1.2 + i as f32 * 0.3, 0.6);
    }
    sound
}

/// Dem Alarm geht unter der Kette der Strom aus.
fn alarm_dying() -> Vec<f32> {
    let mut rng = Rng::new(61);
    let mut sound = honk(1.1, |t| {
        110.0 + 1050.0 * decay(t, 0.34) + 40.0 * sine(t, 13.0)
    });
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        let gate = if sine(t, 9.0 + 14.0 * t) > -0.35 {
            1.0
        } else {
            0.25
        };
        *value = (*value * gate + rng.white() * 0.05) * hit(t, 0.004, 0.55);
    }
    fade_out(&mut sound, 0.4);
    sound
}

fn horn() -> Vec<f32> {
    let mut sound = vec![0.0; samples(0.55)];
    for pitch in [415.0, 523.0] {
        let mut note = honk(0.5, |_| pitch);
        for (i, value) in note.iter_mut().enumerate() {
            let t = i as f32 / RATE;
            // Zweimal kurz
            let press = if (0.17..0.23).contains(&t) { 0.0 } else { 1.0 };
            *value *= press * (t / 0.01).min((0.5 - t) / 0.03).clamp(0.0, 1.0);
        }
        add(&mut sound, &note, 0.0, 0.5);
    }
    low_pass(&mut sound, 3800.0);
    reverb(&mut sound, 0.15, 0.6);
    sound
}

/// Makrofon einer Lokomotive: erst der tiefe, dann der hohe Ton, beide mit viel Nachhall.
fn train_horn() -> Vec<f32> {
    let mut sound = vec![0.0; samples(2.6)];
    for (at, length, chord) in [(0.0, 0.62, [311.0, 370.0]), (0.66, 0.95, [370.0, 466.0])] {
        for pitch in chord {
            // Die Membran braucht einen Augenblick, bis sie voll schwingt.
            let mut note = honk(length, |t| pitch * (1.0 - 0.05 * (-t / 0.03).exp()));
            for (i, value) in note.iter_mut().enumerate() {
                let t = i as f32 / RATE;
                *value *= (t / 0.03).min((length - t) / 0.08).clamp(0.0, 1.0);
            }
            add(&mut sound, &note, at, 0.5);
        }
    }
    low_pass(&mut sound, 2600.0);
    reverb(&mut sound, 0.35, 0.78);
    fade_out(&mut sound, 0.5);
    sound
}

/// Ein Schwarm fliegt auf: viele Flügel durcheinander, dazu zwei, drei raue Rufe.
fn wings(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(2.4)];
    for _ in 0..11 {
        let start = rng.range(0.0, 0.5);
        let beat = rng.range(0.075, 0.11);
        let bright = rng.range(1500.0, 3200.0);
        let strokes = 9 + (rng.range(0.0, 1.0) * 6.0) as usize;
        for stroke in 0..strokes {
            // Je höher sie kommen, desto leiser und ruhiger schlagen sie.
            let share = stroke as f32 / strokes as f32;
            let at = start + stroke as f32 * beat * (1.0 + share * 0.5);
            let flap = sweep(&mut rng, 0.09, bright, bright * 0.35, 0.012, 0.03);
            add(&mut sound, &flap, at, 0.4 * (1.0 - share));
        }
    }
    for _ in 0..3 {
        let at = rng.range(0.1, 1.5);
        let pitch = rng.range(480.0, 640.0);
        let length = rng.range(0.16, 0.26);
        let mut phase = 0.0;
        let call: Vec<f32> = times(length)
            .map(|t| {
                // Die Stimme bricht zum Ende hin ein und schnarrt.
                phase += pitch * (1.0 - 0.35 * t / length) / RATE;
                let buzz = (phase * TAU).sin() + 0.7 * (phase * 2.0 * TAU).sin();
                let rasp = 0.6 + 0.4 * (t * 62.0 * TAU).sin();
                let edge = (t / 0.02).min((length - t) / 0.06).clamp(0.0, 1.0);
                (buzz * 1.6 + rng.range(-0.5, 0.5)).tanh() * rasp * edge
            })
            .collect();
        add(&mut sound, &call, at, 0.3);
    }
    high_pass(&mut sound, 260.0);
    reverb(&mut sound, 0.12, 0.6);
    fade_out(&mut sound, 0.4);
    sound
}

fn splash(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(1.0)];
    add(
        &mut sound,
        &sweep(&mut rng, 0.9, 3800.0, 700.0, 0.004, 0.16),
        0.0,
        1.0,
    );
    for _ in 0..26 {
        let at = 0.03 - rng.range(0.03, 1.0).ln() * 0.17;
        let pitch = rng.range(420.0, 1500.0);
        // Blasen klingen, indem ihr Ton steigt.
        let drop: Vec<f32> = times(0.06)
            .map(|t| sine(t, pitch * (1.0 + t * 7.0)) * hit(t, 0.002, 0.012))
            .collect();
        add(&mut sound, &drop, at, rng.range(0.08, 0.35));
    }
    fade_out(&mut sound, 0.3);
    sound
}

/// Nebelwerfer: sechs dumpfe Abschüsse kurz nacheinander, dann zischt der Rauch heraus.
fn smoke_salvo(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(2.4)];
    for i in 0..6 {
        let at = i as f32 * 0.055 + rng.range(0.0, 0.02);
        let pitch = rng.range(105.0, 150.0);
        let thump: Vec<f32> = times(0.3)
            .map(|t| {
                sine(t, pitch * (1.0 - t)) * hit(t, 0.002, 0.05)
                    + rng.white() * 0.35 * hit(t, 0.001, 0.018)
            })
            .collect();
        add(&mut sound, &thump, at, rng.range(0.7, 1.0));
        let burst = sweep(&mut rng, 0.5, 1500.0, 260.0, 0.002, 0.09);
        add(&mut sound, &burst, at + 0.34, 0.75);
    }
    let hiss = sweep(&mut rng, 1.9, 5200.0, 1500.0, 0.15, 0.65);
    add(&mut sound, &hiss, 0.4, 0.4);
    fade_out(&mut sound, 0.6);
    sound
}

/// Täuschkörper: acht helle, trockene Ausstöße in Paaren, jeder zischt beim Zünden, dann verweht das Brennen.
fn decoys(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(2.2)];
    for i in 0..8 {
        let at = (i / 2) as f32 * 0.13 + rng.range(0.0, 0.03);
        let pitch = rng.range(210.0, 290.0);
        let pop: Vec<f32> = times(0.2)
            .map(|t| {
                sine(t, pitch * (1.0 - 1.6 * t)) * hit(t, 0.001, 0.028)
                    + rng.white() * 0.5 * hit(t, 0.0006, 0.012)
            })
            .collect();
        add(&mut sound, &pop, at, rng.range(0.7, 1.0));
        let flash = sweep(&mut rng, 0.7, 5600.0, 1900.0, 0.01, 0.16);
        add(&mut sound, &flash, at + 0.02, 0.45);
    }
    let burning = sweep(&mut rng, 1.8, 3600.0, 900.0, 0.12, 0.5);
    add(&mut sound, &burning, 0.25, 0.4);
    fade_out(&mut sound, 0.6);
    sound
}

/// Aus einer Attrappe entweicht die Luft: ein Riss, dann ein Pfeifen, das müde wird.
fn deflate() -> Vec<f32> {
    let mut rng = Rng::new(97);
    let mut sound = vec![0.0; samples(2.0)];
    let tear = sweep(&mut rng, 0.25, 2600.0, 600.0, 0.001, 0.05);
    add(&mut sound, &tear, 0.0, 0.9);
    let air = sweep(&mut rng, 1.9, 4300.0, 480.0, 0.04, 0.6);
    add(&mut sound, &air, 0.04, 0.8);
    let whistle: Vec<f32> = times(1.7)
        .map(|t| sine(t, 640.0 - 150.0 * t + 14.0 * (t * 41.0).sin()) * hit(t, 0.06, 0.55))
        .collect();
    add(&mut sound, &whistle, 0.06, 0.16);
    fade_out(&mut sound, 0.5);
    sound
}

/// Fontäne aus einem Hydranten, als Schleife.
fn water() -> Vec<f32> {
    let mut rng = Rng::new(64);
    let (mut hiss, mut body) = (Filter::default(), Filter::default());
    let mut flutter = 0.0;
    let sound: Vec<f32> = times(2.4)
        .map(|_| {
            flutter += (rng.white() - flutter) * 0.004;
            let upper = hiss.step(rng.white(), 3300.0, 0.7).band;
            let lower = body.step(rng.white(), 700.0, 0.8).band;
            (upper + lower * 0.8) * (0.7 + flutter * 5.0)
        })
        .collect();
    let mut sound = close_loop(sound, samples(2.0));
    low_pass_loop(&mut sound, 6500.0);
    sound
}

/// Bombe im freien Fall: Der Ton sinkt, das Rauschen der Luft schwillt an.
fn bomb(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let top = rng.range(1500.0, 1800.0);
    let mut phase = 0.0;
    let mut filter = Filter::default();
    let mut sound: Vec<f32> = times(1.25)
        .map(|t| {
            let share = t / 1.25;
            let pitch = top * (1.0 - 0.55 * share) * (1.0 + 0.008 * sine(t, 23.0));
            phase += pitch / RATE;
            let air = filter.step(rng.white(), pitch * 0.7, 0.8).band;
            let tone = (phase * TAU).sin() * 0.4;
            (tone + air * (0.3 + share)) * (t / 0.12).min(1.0) * (0.35 + 0.65 * share)
        })
        .collect();
    fade_out(&mut sound, 0.12);
    sound
}

/// Hohler Kunststoff schlägt auf.
fn bonk() -> Vec<f32> {
    let mut rng = Rng::new(68);
    let mut sound = vec![0.0; samples(0.8)];
    for (at, gain) in [(0.0, 1.0), (0.21, 0.5), (0.34, 0.25)] {
        for (pitch, length) in [(118.0, 0.09), (207.0, 0.06), (391.0, 0.03)] {
            add(&mut sound, &thud(pitch, length), at, gain * 0.7);
        }
        add(
            &mut sound,
            &sweep(&mut rng, 0.1, 1800.0, 400.0, 0.0008, 0.015),
            at,
            gain * 0.7,
        );
    }
    fade_out(&mut sound, 0.2);
    sound
}

/// Leeres Fass scheppert.
fn clank(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(1.1)];
    for (at, gain) in [(0.0, 1.0), (0.17, 0.55), (0.3, 0.35), (0.4, 0.2)] {
        let base = rng.range(205.0, 260.0);
        add(&mut sound, &metal(&mut rng, base, 0.13), at, gain);
        add(&mut sound, &thud(96.0, 0.05), at, gain * 0.3);
    }
    fade_out(&mut sound, 0.3);
    sound
}

/// Schnee oder Stroh wird zusammengedrückt.
fn crunch(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(0.6)];
    for _ in 0..60 {
        let at = rng.range(0.0, 1.0).powf(1.3) * 0.4;
        let tone = rng.range(700.0, 3200.0);
        let grain = sweep(&mut rng, 0.05, tone, tone * 0.6, 0.002, 0.009);
        add(&mut sound, &grain, at, rng.range(0.2, 0.7));
    }
    add(&mut sound, &thud(74.0, 0.07), 0.0, 0.6);
    fade_out(&mut sound, 0.2);
    sound
}

/// Holzmast bricht, ächzt und schlägt auf.
fn timber(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(1.9)];
    for (at, gain) in [(0.0, 1.0), (0.05, 0.7), (0.13, 0.5)] {
        add(
            &mut sound,
            &sweep(&mut rng, 0.2, 3600.0, 500.0, 0.0005, 0.022),
            at,
            gain * 1.5,
        );
    }
    let mut filter = Filter::default();
    let mut phase = 0.0;
    let creak: Vec<f32> = times(0.95)
        .map(|t| {
            phase += (34.0 + 46.0 * t) / RATE;
            // Ruckeln: kurze Stöße, die immer dichter folgen
            let jerk = (1.0 - phase.fract()).powi(9);
            filter
                .step(jerk * rng.range(0.6, 1.0), 820.0 + 500.0 * t, 5.0)
                .band
                * hit(t, 0.1, 0.6)
        })
        .collect();
    add(&mut sound, &creak, 0.12, 1.6);
    add(&mut sound, &thud(58.0, 0.14), 1.15, 1.2);
    add(
        &mut sound,
        &sweep(&mut rng, 0.4, 900.0, 200.0, 0.002, 0.07),
        1.15,
        1.0,
    );
    fade_out(&mut sound, 0.4);
    sound
}

/// Funken aus einer gerissenen Leitung.
fn zap() -> Vec<f32> {
    let mut rng = Rng::new(74);
    let mut filter = Filter::default();
    let mut sound: Vec<f32> = times(0.7)
        .map(|t| {
            let hum = sine(t, 100.0) + 0.5 * sine(t, 300.0);
            let arc = if hum + rng.range(-0.4, 0.4) > 0.25 {
                1.0
            } else {
                0.06
            };
            let crack = filter.step(rng.white(), 4200.0, 0.8).band * arc;
            (crack + hum * 0.16) * hit(t, 0.002, 0.2)
        })
        .collect();
    fade_out(&mut sound, 0.2);
    sound
}

/// Eine Funkverbindung geht im Rauschen unter: Pfeifen, das zerhackt wird und abstürzt.
fn jamming() -> Vec<f32> {
    let mut rng = Rng::new(83);
    let mut filter = Filter::default();
    let mut phase = 0.0_f32;
    let mut gate = 1.0;
    let mut left = 0;
    let mut sound: Vec<f32> = times(0.9)
        .map(|t| {
            if left == 0 {
                gate = if rng.range(0.0, 1.0) < 0.6 { 1.0 } else { 0.0 };
                left = rng.range(RATE * 0.012, RATE * 0.045) as u32;
            }
            left -= 1;
            phase += (1500.0 - 1100.0 * t + 90.0 * sine(t, 31.0)) / RATE;
            let whistle = (phase * std::f32::consts::TAU).sin() * gate * 0.5;
            let noise = filter.step(rng.white(), 2600.0, 0.9).band * (1.2 - gate * 0.6);
            (whistle + noise) * hit(t, 0.004, 0.32)
        })
        .collect();
    fade_out(&mut sound, 0.2);
    sound
}

/// Motorsäge: Der Zweitakter heult auf, zieht durchs Holz und wird dabei tiefer, dann läuft er leer.
fn saw(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let (mut body, mut chips) = (Filter::default(), Filter::default());
    let mut phase = 0.0;
    let wobble = rng.range(5.0, 8.0);
    let mut sound: Vec<f32> = times(1.5)
        .map(|t| {
            let bite = ((t - 0.22) / 0.12).clamp(0.0, 1.0) * ((1.15 - t) / 0.1).clamp(0.0, 1.0);
            let rise = (t / 0.16).min(1.0);
            let pitch = 62.0 + 78.0 * rise - 34.0 * bite + 3.0 * sine(t, wobble)
                - 40.0 * (t - 1.15).max(0.0);
            phase += pitch / RATE;
            // Jeder Zündtakt ein kurzer, harter Stoß, jeder zweite etwas schwächer
            let beat = phase.fract();
            let weak = if phase as u32 % 2 == 0 { 1.0 } else { 0.72 };
            let stroke = (1.0 - beat).powi(5) * weak - 0.16;
            let engine = body.step(stroke, 900.0 + 500.0 * rise, 1.4).low;
            let wood =
                chips.step(rng.white(), 2600.0, 1.1).band * bite * (0.6 + 0.4 * stroke.max(0.0));
            (engine * 1.3 + wood * 0.4) * (t / 0.05).min(1.0)
        })
        .collect();
    fade_out(&mut sound, 0.35);
    sound
}

/// Lichtbogen beim Schweißen: unruhiges Prasseln, dazwischen setzt er kurz aus.
fn weld(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut filter = Filter::default();
    let mut burning = 1.0;
    let mut left = 0;
    let mut sound: Vec<f32> = times(0.8)
        .map(|t| {
            if left == 0 {
                burning = if rng.range(0.0, 1.0) < 0.8 { 1.0 } else { 0.1 };
                left = rng.range(RATE * 0.004, RATE * 0.05) as u32;
            }
            left -= 1;
            let hum = 0.7 + 0.3 * sine(t, 100.0);
            let hiss = filter.step(rng.white(), 3400.0, 0.7).band;
            let drop = if rng.range(0.0, 1.0) < 0.004 {
                0.8
            } else {
                0.0
            };
            (hiss * hum + drop) * burning * (t / 0.04).min(1.0)
        })
        .collect();
    fade_out(&mut sound, 0.25);
    sound
}

/// Rathausglocke: Teiltöne, die nicht ganz zueinander passen, der tiefste klingt am längsten.
fn bell() -> Vec<f32> {
    const PARTIALS: [(f32, f32, f32); 7] = [
        (0.5, 0.5, 1.5),
        (1.0, 1.0, 1.1),
        (1.19, 0.7, 0.8),
        (1.5, 0.4, 0.55),
        (2.0, 0.65, 0.5),
        (2.74, 0.35, 0.26),
        (4.1, 0.25, 0.12),
    ];
    let mut rng = Rng::new(79);
    let mut sound: Vec<f32> = times(3.6)
        .map(|t| {
            let ring: f32 = PARTIALS
                .iter()
                // Zwei fast gleiche Töne schweben gegeneinander.
                .map(|(pitch, share, last)| {
                    let tone = sine(t, 392.0 * pitch) + 0.6 * sine(t, 392.0 * pitch + 0.9);
                    tone * share * decay(t, *last)
                })
                .sum();
            ring + rng.white() * 0.5 * decay(t, 0.008)
        })
        .collect();
    fade_out(&mut sound, 0.6);
    sound
}

pub fn once() -> Vec<(String, Vec<f32>)> {
    let sounds = [
        ("crush_1", crush(51)),
        ("crush_2", crush(52)),
        ("glass_1", glass(54)),
        ("glass_2", glass(55)),
        ("alarm_dying", alarm_dying()),
        ("horn", horn()),
        ("train_horn", train_horn()),
        ("wings_1", wings(81)),
        ("wings_2", wings(82)),
        ("splash_1", splash(62)),
        ("splash_2", splash(63)),
        ("bomb_1", bomb(91)),
        ("bomb_2", bomb(92)),
        ("bonk", bonk()),
        ("smoke_1", smoke_salvo(94)),
        ("smoke_2", smoke_salvo(95)),
        ("flares_1", decoys(98)),
        ("flares_2", decoys(99)),
        ("deflate", deflate()),
        ("clank_1", clank(69)),
        ("clank_2", clank(70)),
        ("crunch_1", crunch(71)),
        ("crunch_2", crunch(72)),
        ("timber_1", timber(73)),
        ("timber_2", timber(75)),
        ("zap", zap()),
        ("jamming", jamming()),
        ("bell", bell()),
        ("saw_1", saw(81)),
        ("saw_2", saw(84)),
        ("weld_1", weld(76)),
        ("weld_2", weld(77)),
        ("weld_3", weld(78)),
    ];
    sounds
        .into_iter()
        .map(|(name, sound)| (name.into(), sound))
        .collect()
}

pub fn looped() -> Vec<(String, Vec<f32>)> {
    vec![("car_alarm".into(), car_alarm()), ("water".into(), water())]
}
