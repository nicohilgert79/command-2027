// SPDX-License-Identifier: GPL-3.0-or-later
//! Schüsse, Einschläge und Explosionen.

use crate::dsp::*;

type Sound = (String, Vec<f32>);

/// Ein Knall besteht aus der Druckfront, einem Körper zwischen etwa 120 und 700 Hertz, einem fallenden
/// Grundton und dem Nachgrollen. Der Körper macht ihn auch auf kleinen Lautsprechern wuchtig: Fehlt er, bleibt
/// dort nur das helle Prasseln der Front.
struct Bang {
    seconds: f32,
    /// Druckfront: Stärke, Dauer, Grenzfrequenz
    front: (f32, f32, f32),
    /// Körper: Grenzfrequenz am Anfang und Ende, Dauer, Stärke
    body: (f32, f32, f32, f32),
    /// Grundton: Tonhöhe am Anfang und Ende, Dauer, Stärke
    thump: (f32, f32, f32, f32),
    /// Grollen: Grenzfrequenz, Dauer, Stärke
    rumble: (f32, f32, f32),
    /// Weitere Stöße kurz nach dem ersten
    bursts: u32,
    drive: f32,
    /// Nachhall im Freien: Stärke und Dauer
    outdoors: (f32, f32),
}

fn bang(seed: u32, bang: &Bang) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut stages = vec![(0.0, 1.0)];
    for i in 1..=bang.bursts {
        stages.push((rng.range(0.01, 0.045) * i as f32, rng.range(0.35, 0.75)));
    }
    let detune = rng.range(0.93, 1.07);
    let (from, to, length, weight) = bang.body;
    let (high, low, fall, thump) = bang.thump;
    let (dull, long, rumble) = bang.rumble;
    let (sharp, short, bright) = bang.front;
    let mut filters = [Filter::default(); 8];
    let [front, tilt, body, chest, deep, floor, veil, haze] = &mut filters;
    let mut phase = 0.0;
    let mut swell = 1.0;
    let mut sound = Vec::new();
    for t in times(bang.seconds) {
        let force: f32 = stages
            .iter()
            .map(|(at, gain)| gain * hit(t - at, 0.0015, length))
            .sum();
        let cutoff = (to + (from - to) * decay(t, length * 0.4)) * detune;
        let noise = body.step(rng.white(), cutoff, 0.7).low * 1.3
            + chest.step(rng.white(), 260.0 * detune, 0.55).band * 1.5;
        phase += (low + (high - low) * decay(t, fall * 0.35)) * detune / RATE;
        let tone = (phase * std::f32::consts::TAU).sin() * hit(t, 0.003, fall) * thump;
        // Das Grollen schwillt unregelmäßig an und ab.
        swell += (rng.range(0.2, 1.8) - swell) * 0.0009;
        let distant = deep.step(rng.white(), dull, 0.7).low;
        let grumble =
            floor.step(distant, dull * 1.4, 0.7).low * hit(t, 0.05, long) * rumble * swell * 4.0;
        // Übersteuert bekommt der tiefe Stoß Obertöne, wie in jeder Aufnahme eines Geschützes.
        let blow = ((noise * force * weight + tone) * bang.drive + 0.12).tanh() - 0.12_f32.tanh();
        let crack = tilt.step(rng.white(), bright, 0.6).low;
        let crack = front.step(crack, 500.0, 0.6).high * hit(t, 0.0006, short) * sharp;
        // Auch das Übersteuerte wird rasch dunkel, sonst zischte es nach.
        let bright = 650.0 + 8000.0 * decay(t, length * 0.45);
        let shaded = veil.step(blow, bright, 0.6).low;
        sound.push(haze.step(shaded, bright * 1.5, 0.6).low + crack + grumble);
    }
    let (amount, spread) = bang.outdoors;
    outdoors(&mut sound, &mut rng, amount, spread);
    drive(&mut sound, 0.9);
    high_pass(&mut sound, 30.0);
    fade_out(&mut sound, bang.seconds * 0.4);
    sound
}

/// Derselbe Knall aus einigen Hundert Metern: Die Front ist verschluckt, was bleibt, rollt heran.
fn from_afar(seed: u32, near: &[f32], cutoff: f32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = near.to_vec();
    sound.resize(near.len() + samples(1.2), 0.0);
    low_pass(&mut sound, cutoff * 1.6);
    low_pass(&mut sound, cutoff);
    outdoors(&mut sound, &mut rng, 1.5, 2.4);
    // Druckfront verschliffen
    for (i, value) in sound.iter_mut().enumerate().take(samples(0.02)) {
        *value *= i as f32 / samples(0.02) as f32;
    }
    let whole = sound.len() as f32 / RATE;
    fade_out(&mut sound, whole * 0.4);
    sound
}

/// Die Haubitze ist eine fertige Aufnahme von ElevenLabs, siehe `game/assets/QUELLEN.md`: 32 kHz, eine Spur,
/// 16 Bit. `pitch` unter 1 macht sie tiefer und länger.
fn howitzer(pitch: f32) -> Vec<f32> {
    const HEADER: usize = 44;
    let recording: Vec<f32> = include_bytes!("../recordings/howitzer.wav")[HEADER..]
        .chunks_exact(2)
        .map(|pair| i16::from_le_bytes([pair[0], pair[1]]) as f32 / 32768.0)
        .collect();
    let first = recording.iter().position(|v| v.abs() > 0.02).unwrap_or(0);
    let recording = &recording[first..];
    let count = ((recording.len() - 1) as f32 / pitch) as usize;
    let mut sound: Vec<f32> = (0..count)
        .map(|i| {
            let at = i as f32 * pitch;
            let (from, share) = (at as usize, at.fract());
            recording[from] * (1.0 - share) + recording[from + 1] * share
        })
        .collect();
    fade_out(&mut sound, 0.8);
    sound
}

/// Trümmer, die nach und nach aufschlagen: `count` kurze Geräusche, die meisten am Anfang.
pub fn debris(
    seed: u32,
    seconds: f32,
    start: f32,
    spread: f32,
    count: u32,
    tones: (f32, f32),
) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(seconds)];
    for _ in 0..count {
        let at = start - rng.range(0.02, 1.0).ln() * spread;
        let tone = rng.range(tones.0.ln(), tones.1.ln()).exp();
        let length = rng.range(0.006, 0.05);
        let mut filter = Filter::default();
        let grain: Vec<f32> = times(length * 5.0)
            .map(|t| filter.step(rng.white(), tone, 2.2).band * hit(t, 0.001, length))
            .collect();
        let gain = rng.range(0.15, 1.0).powi(2) * decay(at - start, spread * 2.0);
        add(&mut sound, &grain, at, gain);
    }
    sound
}

/// Angeschlagenes Metall: viele eng liegende Teiltöne ohne gemeinsamen Grundton, die hohen verklingen zuerst,
/// dazu das Geräusch des Aufschlags. Wenige reine Töne klängen wie eine Blechdose.
pub fn metal(rng: &mut Rng, base: f32, length: f32) -> Vec<f32> {
    let partials: Vec<_> = (0..22)
        .map(|i| {
            let ratio = 1.0 + i as f32 * 0.31 * rng.range(0.75, 1.25);
            let gain = rng.range(0.25, 1.0) / ratio.powf(0.9);
            let phase = rng.range(0.0, std::f32::consts::TAU);
            (
                base * ratio,
                gain,
                length * rng.range(0.5, 1.0) / ratio.powf(0.8),
                phase,
            )
        })
        .collect();
    let mut knock = Filter::default();
    times(length * 4.0)
        .map(|t| {
            let tones = partials.iter().map(|(f, gain, l, phase)| {
                (t * f * std::f32::consts::TAU + phase).sin() * gain * hit(t, 0.0008, *l)
            });
            let strike = knock.step(rng.white(), base * 3.0, 0.7).low * hit(t, 0.0006, 0.007);
            tones.sum::<f32>() * 0.2 + strike * 2.2
        })
        .collect()
}

/// Blech knickt: ein kurzes Rauschen, das einige stark gedämpfte Hohlräume anregt. `tone` ist der tiefste.
pub fn buckle(rng: &mut Rng, tone: f32, length: f32) -> Vec<f32> {
    let mut hollows: Vec<_> = [1.0, 1.7, 2.6, 4.1]
        .iter()
        .map(|p| {
            let gain = rng.range(0.4, 1.0) / f32::sqrt(*p);
            (Filter::default(), tone * p * rng.range(0.85, 1.2), gain)
        })
        .collect();
    // Beim Knicken gleitet die Tonhöhe.
    let slide = rng.range(-0.35, 0.2);
    times(length * 5.0)
        .map(|t| {
            let push = rng.white() * hit(t, 0.0015, length);
            let bend = 1.0 + slide * (t / length).min(2.0) * 0.5;
            let sum = hollows
                .iter_mut()
                .map(|(filter, f, gain)| filter.step(push, *f * bend, 2.6).band * *gain);
            sum.sum::<f32>() * 2.0
        })
        .collect()
}

/// Rakete: Zündung, dann Fauchen, das sich entfernt.
fn launch(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let (mut hiss, mut roar) = (Filter::default(), Filter::default());
    let shift = rng.range(0.9, 1.12);
    let mut flutter = 0.0;
    let mut sound: Vec<f32> = times(2.0)
        .map(|t| {
            flutter += (rng.white() - flutter) * 0.02;
            let force = hit(t, 0.035, 0.42) * (1.0 + flutter * 2.5);
            let far = 1.0 / (1.0 + t * 1.8);
            let upper = hiss.step(rng.white(), 3400.0 * far * shift, 0.9).band * force * 1.5;
            let lower = roar.step(rng.white(), 520.0 * far * shift, 1.0).low * force * 1.8;
            upper + lower
        })
        .collect();
    let pop = bang(
        seed + 90,
        &Bang {
            seconds: 0.5,
            front: (0.4, 0.01, 3000.0),
            body: (2200.0, 220.0, 0.05, 1.3),
            thump: (150.0, 60.0, 0.09, 0.7),
            rumble: (150.0, 0.1, 0.0),
            bursts: 0,
            drive: 1.4,
            outdoors: (0.0, 0.1),
        },
    );
    add(&mut sound, &pop, 0.0, 0.7);
    drive(&mut sound, 1.3);
    echo(&mut sound, &mut rng, 0.5);
    fade_out(&mut sound, 0.7);
    sound
}

fn ricochet(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut sound = vec![0.0; samples(0.5)];
    let base = rng.range(620.0, 1250.0);
    add(&mut sound, &metal(&mut rng, base, 0.07), 0.0, 0.8);
    let mut filter = Filter::default();
    let knock: Vec<f32> = times(0.12)
        .map(|t| filter.step(rng.white(), 2300.0, 0.8).band * hit(t, 0.0005, 0.018) * 2.0)
        .collect();
    add(&mut sound, &knock, 0.0, 1.0);
    fade_out(&mut sound, 0.2);
    sound
}

fn dirt(seed: u32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut filter = Filter::default();
    let mut sound: Vec<f32> = times(0.6)
        .map(|t| {
            let thud = filter
                .step(rng.white(), 260.0 + 1500.0 * decay(t, 0.02), 0.8)
                .low;
            thud * hit(t, 0.001, 0.07) * 1.8 + sine(t, 75.0) * hit(t, 0.002, 0.06) * 0.7
        })
        .collect();
    add(
        &mut sound,
        &debris(seed + 7, 0.6, 0.05, 0.1, 40, (900.0, 4200.0)),
        0.0,
        0.35,
    );
    fade_out(&mut sound, 0.2);
    sound
}

/// Ein Gebäude stürzt ein: Poltern, Bersten und viel Schutt.
fn collapse() -> Vec<f32> {
    let mut rng = Rng::new(77);
    let (mut deep, mut mid) = (Filter::default(), Filter::default());
    let mut swell = 0.8;
    let mut sound: Vec<f32> = times(5.5)
        .map(|t| {
            swell += (rng.range(0.0, 2.0) - swell) * 0.0016;
            let force = (t / 0.35).min(1.0)
                * decay(t - 1.2, 1.0)
                    .min(1.0)
                    .max(if t < 1.2 { 1.0 } else { 0.0 });
            let low = deep.step(rng.white(), 170.0, 0.8).low * 4.2;
            let upper = mid.step(rng.white(), 900.0, 0.6).band * 0.5;
            (low + upper) * force * swell
        })
        .collect();
    add(
        &mut sound,
        &debris(78, 5.5, 0.1, 1.1, 420, (180.0, 1500.0)),
        0.0,
        1.5,
    );
    add(
        &mut sound,
        &debris(79, 5.5, 0.4, 1.3, 260, (1200.0, 5200.0)),
        0.0,
        0.5,
    );
    for _ in 0..7 {
        let base = rng.range(170.0, 420.0);
        let beam = metal(&mut rng, base, 0.18);
        add(&mut sound, &beam, rng.range(0.1, 2.2), rng.range(0.1, 0.3));
    }
    drive(&mut sound, 1.2);
    fade_out(&mut sound, 1.8);
    sound
}

pub fn all() -> Vec<Sound> {
    let cannon = Bang {
        seconds: 2.8,
        front: (1.1, 0.01, 3800.0),
        body: (2600.0, 170.0, 0.18, 1.6),
        thump: (150.0, 46.0, 0.26, 1.0),
        rumble: (210.0, 0.8, 0.4),
        bursts: 1,
        drive: 1.9,
        outdoors: (0.8, 1.6),
    };
    let autocannon = Bang {
        seconds: 0.9,
        front: (1.3, 0.006, 6000.0),
        body: (3000.0, 280.0, 0.05, 1.5),
        thump: (210.0, 85.0, 0.07, 0.8),
        rumble: (280.0, 0.18, 0.2),
        bursts: 0,
        drive: 1.7,
        outdoors: (0.5, 0.6),
    };
    let rifle = Bang {
        seconds: 0.5,
        front: (2.6, 0.006, 11000.0),
        body: (4600.0, 520.0, 0.02, 1.0),
        thump: (260.0, 130.0, 0.025, 0.35),
        rumble: (420.0, 0.09, 0.12),
        bursts: 0,
        drive: 1.4,
        outdoors: (0.45, 0.4),
    };
    let small = Bang {
        seconds: 2.0,
        front: (0.7, 0.01, 4200.0),
        body: (2800.0, 180.0, 0.15, 1.5),
        thump: (135.0, 48.0, 0.2, 0.9),
        rumble: (220.0, 0.55, 0.4),
        bursts: 2,
        drive: 1.8,
        outdoors: (0.6, 1.2),
    };
    let medium = Bang {
        seconds: 3.6,
        front: (0.5, 0.015, 3000.0),
        body: (1800.0, 130.0, 0.32, 1.5),
        thump: (105.0, 36.0, 0.42, 1.1),
        rumble: (180.0, 1.05, 0.6),
        bursts: 4,
        drive: 1.9,
        outdoors: (0.8, 2.0),
    };
    let large = Bang {
        seconds: 5.5,
        front: (0.4, 0.024, 2200.0),
        body: (1200.0, 100.0, 0.55, 1.5),
        thump: (80.0, 29.0, 0.75, 1.3),
        rumble: (140.0, 1.9, 0.8),
        bursts: 6,
        drive: 2.0,
        outdoors: (0.9, 3.0),
    };
    let flak = Bang {
        seconds: 1.0,
        front: (0.5, 0.006, 3600.0),
        body: (1900.0, 260.0, 0.06, 1.4),
        thump: (180.0, 85.0, 0.06, 0.6),
        rumble: (280.0, 0.22, 0.25),
        bursts: 1,
        drive: 1.5,
        outdoors: (0.8, 0.8),
    };
    let mut sounds = Vec::new();
    // Startwert des Zufalls, Name, Zahl der Fassungen
    let kinds = [
        (0, "cannon", 3, &cannon),
        (2, "autocannon", 3, &autocannon),
        (3, "rifle", 4, &rifle),
        (4, "explosion_small", 3, &small),
        (5, "explosion_medium", 3, &medium),
        (6, "explosion_large", 2, &large),
        (7, "flak", 2, &flak),
    ];
    for (group, name, count, form) in kinds {
        for i in 1..=count {
            let seed = group * 100 + i;
            let mut sound = bang(seed, form);
            if name.starts_with("explosion") {
                let (count, spread, gain) = match name {
                    "explosion_small" => (26, 0.16, 0.25),
                    "explosion_medium" => (90, 0.42, 0.3),
                    _ => (170, 0.8, 0.3),
                };
                let rest = debris(
                    seed + 50,
                    form.seconds,
                    0.12,
                    spread,
                    count,
                    (700.0, 5000.0),
                );
                add(&mut sound, &rest, 0.0, gain);
                fade_out(&mut sound, form.seconds * 0.25);
            }
            // Was weit trägt, hat eine eigene Fassung für die Ferne.
            let dull = match name {
                "cannon" | "explosion_medium" => 420.0,
                "explosion_large" => 330.0,
                _ => 0.0,
            };
            if dull > 0.0 {
                let far = from_afar(seed + 30, &sound, dull);
                sounds.push((format!("{name}_far_{i}"), far));
            }
            sounds.push((format!("{name}_{i}"), sound));
        }
    }
    for (i, pitch) in [(1, 1.0), (2, 0.93)] {
        let sound = howitzer(pitch);
        sounds.push((
            format!("howitzer_far_{i}"),
            from_afar(130 + i, &sound, 330.0),
        ));
        sounds.push((format!("howitzer_{i}"), sound));
    }
    sounds.extend((1..=2).map(|i| (format!("launch_{i}"), launch(800 + i))));
    sounds.extend((1..=3).map(|i| (format!("ricochet_{i}"), ricochet(900 + i))));
    sounds.extend((1..=2).map(|i| (format!("dirt_{i}"), dirt(950 + i))));
    sounds.push(("collapse".into(), collapse()));
    sounds
}
