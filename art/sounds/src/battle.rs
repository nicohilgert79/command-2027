// SPDX-License-Identifier: GPL-3.0-or-later
//! Schüsse, Einschläge und Explosionen.

use crate::dsp::*;

type Sound = (String, Vec<f32>);

/// Ein Knall besteht aus einem scharfen Riss, dem Körper (Rauschen, das immer dumpfer wird), einem
/// fallenden Grundton und dem Nachgrollen.
struct Bang {
    seconds: f32,
    crack: f32,
    crack_length: f32,
    /// Grenzfrequenz am Anfang und Ende, Dauer
    body: (f32, f32, f32),
    /// Tonhöhe am Anfang und Ende, Dauer, Stärke
    thump: (f32, f32, f32, f32),
    /// Grenzfrequenz, Dauer, Stärke
    rumble: (f32, f32, f32),
    /// Weitere Stöße kurz nach dem ersten
    bursts: u32,
    drive: f32,
    echo: f32,
}

fn bang(seed: u32, bang: &Bang) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let mut stages = vec![(0.0, 1.0)];
    for i in 1..=bang.bursts {
        stages.push((rng.range(0.01, 0.045) * i as f32, rng.range(0.35, 0.75)));
    }
    let detune = rng.range(0.93, 1.07);
    let (from, to, length) = bang.body;
    let (high, low, fall, thump) = bang.thump;
    let (dull, long, rumble) = bang.rumble;
    let (mut riss, mut body, mut deep, mut floor) = (
        Filter::default(),
        Filter::default(),
        Filter::default(),
        Filter::default(),
    );
    let mut phase = 0.0;
    let mut swell = 1.0;
    let mut sound = Vec::new();
    for t in times(bang.seconds) {
        let force: f32 = stages
            .iter()
            .map(|(at, gain)| gain * hit(t - at, 0.0012, length))
            .sum();
        let crack = riss.step(rng.white(), 1400.0, 0.7).high
            * hit(t, 0.0004, bang.crack_length)
            * bang.crack;
        let cutoff = to + (from - to) * decay(t, length * 0.45);
        let mid = body.step(rng.white(), cutoff * detune, 0.75).low * force * 1.6;
        phase += (low + (high - low) * decay(t, fall * 0.35)) * detune / RATE;
        let tone = (phase * std::f32::consts::TAU).sin() * hit(t, 0.003, fall) * thump;
        // Das Grollen schwillt unregelmäßig an und ab.
        swell += (rng.range(0.2, 1.8) - swell) * 0.0009;
        let noise = deep.step(rng.white(), dull, 0.8).low;
        let grumble =
            floor.step(noise, dull * 1.4, 0.7).low * hit(t, 0.05, long) * rumble * swell * 5.0;
        sound.push(crack + mid + tone + grumble);
    }
    drive(&mut sound, bang.drive);
    echo(&mut sound, &mut rng, bang.echo);
    high_pass(&mut sound, 26.0);
    fade_out(&mut sound, bang.seconds * 0.35);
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

/// Angeschlagenes Metall: Teiltöne ohne gemeinsamen Grundton.
pub fn metal(rng: &mut Rng, base: f32, length: f32) -> Vec<f32> {
    let partials: Vec<_> = [1.0, 1.53, 2.17, 2.81, 3.64, 4.73, 5.9]
        .iter()
        .map(|p| {
            (
                base * p * rng.range(0.97, 1.03),
                rng.range(0.4, 1.0) / p.sqrt(),
                length / p.sqrt(),
            )
        })
        .collect();
    times(length * 5.0)
        .map(|t| {
            let tones = partials
                .iter()
                .map(|(f, gain, l)| sine(t, *f) * gain * hit(t, 0.0006, *l));
            tones.sum::<f32>() * 0.4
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
            crack: 0.5,
            crack_length: 0.012,
            body: (2600.0, 200.0, 0.05),
            thump: (150.0, 60.0, 0.09, 0.7),
            rumble: (150.0, 0.1, 0.0),
            bursts: 0,
            drive: 1.4,
            echo: 0.0,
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
        seconds: 2.4,
        crack: 1.5,
        crack_length: 0.014,
        body: (6500.0, 150.0, 0.16),
        thump: (125.0, 40.0, 0.3, 1.1),
        rumble: (170.0, 0.75, 0.5),
        bursts: 1,
        drive: 2.2,
        echo: 0.75,
    };
    let howitzer = Bang {
        seconds: 3.0,
        crack: 0.9,
        crack_length: 0.018,
        body: (3600.0, 110.0, 0.24),
        thump: (95.0, 31.0, 0.46, 1.4),
        rumble: (130.0, 1.1, 0.7),
        bursts: 2,
        drive: 2.0,
        echo: 0.8,
    };
    let autocannon = Bang {
        seconds: 0.8,
        crack: 1.1,
        crack_length: 0.008,
        body: (4800.0, 260.0, 0.045),
        thump: (190.0, 75.0, 0.07, 0.9),
        rumble: (240.0, 0.16, 0.25),
        bursts: 0,
        drive: 1.9,
        echo: 0.45,
    };
    let rifle = Bang {
        seconds: 0.5,
        crack: 1.3,
        crack_length: 0.005,
        body: (5200.0, 520.0, 0.02),
        thump: (260.0, 130.0, 0.025, 0.35),
        rumble: (420.0, 0.09, 0.12),
        bursts: 0,
        drive: 1.6,
        echo: 0.4,
    };
    let small = Bang {
        seconds: 1.8,
        crack: 0.9,
        crack_length: 0.012,
        body: (4200.0, 170.0, 0.13),
        thump: (120.0, 42.0, 0.2, 0.9),
        rumble: (190.0, 0.5, 0.5),
        bursts: 2,
        drive: 2.1,
        echo: 0.55,
    };
    let medium = Bang {
        seconds: 3.4,
        crack: 0.8,
        crack_length: 0.018,
        body: (3600.0, 105.0, 0.3),
        thump: (88.0, 31.0, 0.45, 1.2),
        rumble: (150.0, 1.0, 0.8),
        bursts: 4,
        drive: 2.3,
        echo: 0.7,
    };
    let large = Bang {
        seconds: 5.5,
        crack: 0.7,
        crack_length: 0.03,
        body: (2700.0, 75.0, 0.55),
        thump: (66.0, 25.0, 0.8, 1.5),
        rumble: (115.0, 1.9, 1.1),
        bursts: 6,
        drive: 2.5,
        echo: 0.9,
    };
    let flak = Bang {
        seconds: 0.9,
        crack: 0.5,
        crack_length: 0.008,
        body: (2300.0, 240.0, 0.05),
        thump: (170.0, 80.0, 0.06, 0.6),
        rumble: (260.0, 0.2, 0.3),
        bursts: 1,
        drive: 1.6,
        echo: 0.8,
    };
    let mut sounds = Vec::new();
    let kinds = [
        ("cannon", 3, &cannon),
        ("howitzer", 2, &howitzer),
        ("autocannon", 3, &autocannon),
        ("rifle", 4, &rifle),
        ("explosion_small", 3, &small),
        ("explosion_medium", 3, &medium),
        ("explosion_large", 2, &large),
        ("flak", 2, &flak),
    ];
    for (index, (name, count, form)) in kinds.into_iter().enumerate() {
        for i in 1..=count {
            let seed = index as u32 * 100 + i;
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
            sounds.push((format!("{name}_{i}"), sound));
        }
    }
    sounds.extend((1..=2).map(|i| (format!("launch_{i}"), launch(800 + i))));
    sounds.extend((1..=3).map(|i| (format!("ricochet_{i}"), ricochet(900 + i))));
    sounds.extend((1..=2).map(|i| (format!("dirt_{i}"), dirt(950 + i))));
    sounds.push(("collapse".into(), collapse()));
    sounds
}
