// SPDX-License-Identifier: GPL-3.0-or-later
//! Klänge ohne Ende: Motoren, Ketten, Rotoren, Feuer und der Hintergrund der Landschaften.

use crate::battle::metal;
use crate::dsp::*;

/// Dieselmotor mit zwölf Zylindern. Jeder zündet etwas anders, das macht den Lauf unruhig.
fn engine() -> Vec<f32> {
    let mut rng = Rng::new(11);
    let seconds = 2.0;
    let mut sound = vec![0.0; samples(seconds)];
    let force: Vec<f32> = (0..12).map(|_| rng.range(0.55, 1.0)).collect();
    // 15 Umläufe zu zwölf Zündungen
    for i in 0..180 {
        let at = (i as f32 + rng.range(-0.06, 0.06)).max(0.0) / 180.0 * seconds;
        let mut filter = Filter::default();
        let tone = rng.range(58.0, 66.0);
        let stroke: Vec<f32> = times(0.09)
            .map(|t| {
                let puff = filter.step(rng.white(), 420.0, 0.9).low * 1.7;
                (sine(t, tone) * 0.9 + puff) * hit(t, 0.002, 0.017)
            })
            .collect();
        add_wrapped(&mut sound, &stroke, at, force[i % 12]);
        // Ventile und Einspritzung
        let mut filter = Filter::default();
        let tick: Vec<f32> = times(0.012)
            .map(|t| filter.step(rng.white(), 2600.0, 1.5).band * hit(t, 0.0005, 0.0025))
            .collect();
        add_wrapped(&mut sound, &tick, at, force[(i + 5) % 12] * 0.4);
    }
    // Turbolader
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        *value += sine(t, 1180.0) * 0.012 + sine(t, 1771.0) * 0.007;
    }
    drive(&mut sound, 1.3);
    low_pass_loop(&mut sound, 3200.0);
    sound
}

/// Kettenglieder schlagen auf die Laufrollen.
fn tracks() -> Vec<f32> {
    let mut rng = Rng::new(12);
    let seconds = 2.0;
    let mut sound = close_loop(rolling(&mut rng, seconds + 0.3, 330.0), samples(seconds));
    for i in 0..44 {
        let at = (i as f32 + rng.range(-0.2, 0.2)).max(0.0) / 44.0 * seconds;
        let link = metal(&mut rng, [310.0, 365.0, 290.0, 410.0][i % 4], 0.022);
        add_wrapped(&mut sound, &link, at, rng.range(0.25, 0.6));
    }
    // Quietschen der Umlenkrolle
    for at in [0.31, 1.27, 1.58] {
        let pitch = rng.range(1500.0, 1900.0);
        let squeak: Vec<f32> = times(0.16)
            .map(|t| {
                let force = (std::f32::consts::PI * t / 0.16).sin();
                sine(t + sine(t, 31.0) * 0.0004, pitch) * force * 0.05
            })
            .collect();
        add_wrapped(&mut sound, &squeak, at, 1.0);
    }
    low_pass_loop(&mut sound, 4200.0);
    sound
}

fn rolling(rng: &mut Rng, seconds: f32, cutoff: f32) -> Vec<f32> {
    let mut filter = Filter::default();
    times(seconds)
        .map(|_| filter.step(rng.white(), cutoff, 0.7).low * 1.1)
        .collect()
}

/// Vier Rotorblätter, jedes schlägt durch die Luft, darüber die Turbine.
fn rotor() -> Vec<f32> {
    let mut rng = Rng::new(13);
    let seconds = 2.0;
    let mut hiss = Filter::default();
    let air: Vec<f32> = times(seconds + 0.3)
        .map(|_| hiss.step(rng.white(), 1500.0, 0.6).band * 0.35)
        .collect();
    let mut sound = close_loop(air, samples(seconds));
    let blades: Vec<f32> = (0..4).map(|_| rng.range(0.85, 1.0)).collect();
    for i in 0..40 {
        let (mut thick, mut slap) = (Filter::default(), Filter::default());
        let beat: Vec<f32> = times(0.11)
            .map(|t| {
                let push = thick.step(rng.white(), 230.0, 1.1).low * 2.6 * hit(t, 0.012, 0.02);
                let snap = slap.step(rng.white(), 950.0, 0.9).band * 0.9 * hit(t, 0.004, 0.009);
                push + snap + sine(t, 68.0) * hit(t, 0.008, 0.022) * 1.1
            })
            .collect();
        add_wrapped(&mut sound, &beat, i as f32 / 40.0 * seconds, blades[i % 4]);
    }
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        *value += sine(t, 2210.0) * 0.022 + sine(t, 3317.0) * 0.012 + sine(t, 1105.0) * 0.016;
    }
    drive(&mut sound, 1.2);
    sound
}

/// Kleiner Kolbenmotor mit Druckpropeller.
fn drone() -> Vec<f32> {
    let mut rng = Rng::new(14);
    let seconds = 2.0;
    let mut hiss = Filter::default();
    let air: Vec<f32> = times(seconds + 0.3)
        .map(|_| hiss.step(rng.white(), 900.0, 0.6).band * 0.25)
        .collect();
    let mut sound = close_loop(air, samples(seconds));
    let gains: Vec<f32> = (1..=16)
        .map(|n| rng.range(0.5, 1.0) / (n as f32).powf(1.1))
        .collect();
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        let throb = 1.0 + 0.18 * sine(t, 5.5) + 0.1 * sine(t, 13.0);
        let tones = gains.iter().enumerate();
        *value += tones
            .map(|(n, gain)| sine(t, 108.0 * (n + 1) as f32) * gain)
            .sum::<f32>()
            * 0.4
            * throb;
    }
    low_pass_loop(&mut sound, 1900.0);
    sound
}

/// Vier große Triebwerke: tiefes Grollen, darüber das Singen der Schaufeln.
fn plane() -> Vec<f32> {
    let mut rng = Rng::new(16);
    let seconds = 4.0;
    let (mut deep, mut wide) = (Filter::default(), Filter::default());
    let mut swell = 1.0;
    let roar: Vec<f32> = times(seconds + 0.5)
        .map(|_| {
            swell += (rng.range(0.4, 1.6) - swell) * 0.0008;
            let low = deep.step(rng.white(), 170.0, 0.8).low * 2.2 * swell;
            low + wide.step(rng.white(), 640.0, 0.6).band * 0.7
        })
        .collect();
    let mut sound = close_loop(roar, samples(seconds));
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        // Leicht verstimmte Triebwerke schweben gegeneinander.
        let whine = sine(t, 1240.0) + sine(t, 1240.5) + 0.6 * sine(t, 1861.25);
        *value += whine * 0.02 + (sine(t, 92.0) + sine(t, 92.75)) * 0.1;
    }
    low_pass_loop(&mut sound, 2600.0);
    sound
}

/// Kampfflugzeug mit Nachbrenner: reißendes Rauschen über tiefem Grollen, dazu das Singen der
/// Verdichter.
fn jet() -> Vec<f32> {
    let mut rng = Rng::new(43);
    let seconds = 4.0;
    let (mut deep, mut wide, mut torn) = (Filter::default(), Filter::default(), Filter::default());
    let mut crackle = 1.0;
    let roar: Vec<f32> = times(seconds + 0.5)
        .map(|_| {
            crackle += (rng.range(0.2, 1.8) - crackle) * 0.02;
            let low = deep.step(rng.white(), 120.0, 0.9).low * 2.6;
            let mid = wide.step(rng.white(), 480.0, 0.5).band * 1.3 * crackle;
            low + mid + torn.step(rng.white(), 1500.0, 0.5).band * 0.5 * crackle * crackle
        })
        .collect();
    let mut sound = close_loop(roar, samples(seconds));
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        *value += (sine(t, 2210.0) + 0.7 * sine(t, 2210.75) + 0.4 * sine(t, 3315.5)) * 0.018;
    }
    low_pass_loop(&mut sound, 4200.0);
    sound
}

/// Ein Hub der Ölpumpe: brummender Motor, ächzendes Lager, am Ende ein dumpfer Schlag.
fn pump() -> Vec<f32> {
    let mut rng = Rng::new(17);
    let seconds = 4.0;
    let mut sound: Vec<f32> = times(seconds)
        .map(|t| {
            let load = 1.0 + 0.35 * sine(t, 1.0 / seconds);
            (sine(t, 50.0) + 0.6 * sine(t, 100.0) + 0.25 * sine(t, 150.0)) * 0.16 * load
        })
        .collect();
    for (at, pitch) in [(0.7, 310.0), (2.75, 255.0)] {
        let mut phase = 0.0;
        let length = 0.85;
        let creak: Vec<f32> = times(length)
            .map(|t| {
                let share = t / length;
                phase += pitch * (1.0 + 0.16 * sine(share, 1.0)) / RATE;
                // Reibung hakt und löst sich viele Male in der Sekunde.
                let stick = sine(t, 37.0 + share * 18.0).max(0.0).powi(3);
                (sine(phase, 1.0) + 0.5 * sine(phase, 2.7)) * stick * sine(share, 0.5)
            })
            .collect();
        add_wrapped(&mut sound, &creak, at, 0.16);
    }
    for (at, gain) in [(0.05, 0.7), (2.05, 0.45)] {
        let mut filter = Filter::default();
        let thud: Vec<f32> = times(0.5)
            .map(|t| {
                let body = sine(t, 74.0) * hit(t, 0.004, 0.07);
                body + filter.step(rng.white(), 520.0, 1.2).low * hit(t, 0.002, 0.03)
            })
            .collect();
        add_wrapped(&mut sound, &thud, at, gain);
    }
    sound
}

/// Güterzug: schwerer Dieselmotor, rollende Räder und zweimal der Doppelschlag am Schienenstoß.
fn train() -> Vec<f32> {
    let mut rng = Rng::new(18);
    let seconds = 2.4;
    let mut sound = close_loop(rolling(&mut rng, seconds + 0.3, 520.0), samples(seconds));
    sound.iter_mut().for_each(|value| *value *= 0.8);
    for i in 0..60 {
        let at = (i as f32 + rng.range(-0.05, 0.05)).max(0.0) / 60.0 * seconds;
        let mut filter = Filter::default();
        let stroke: Vec<f32> = times(0.12)
            .map(|t| {
                let puff = filter.step(rng.white(), 260.0, 0.9).low * 1.8;
                (sine(t, 47.0) * 1.2 + puff) * hit(t, 0.004, 0.026)
            })
            .collect();
        add_wrapped(&mut sound, &stroke, at, rng.range(0.5, 0.8));
    }
    for start in [0.1, 1.3] {
        for (after, gain) in [(0.0, 1.0), (0.14, 0.85), (0.52, 0.8), (0.66, 0.7)] {
            let mut filter = Filter::default();
            let thud: Vec<f32> = times(0.25)
                .map(|t| {
                    let body = sine(t, 96.0) * hit(t, 0.002, 0.035);
                    body + filter.step(rng.white(), 900.0, 1.2).band * hit(t, 0.001, 0.014)
                })
                .collect();
            add_wrapped(&mut sound, &thud, start + after, gain);
            let ring = metal(&mut rng, 420.0, 0.03);
            add_wrapped(&mut sound, &ring, start + after, gain * 0.16);
        }
    }
    low_pass_loop(&mut sound, 3000.0);
    sound
}

fn fire() -> Vec<f32> {
    let mut rng = Rng::new(15);
    let seconds = 4.0;
    let mut filter = Filter::default();
    let mut swell = 1.0;
    let roar: Vec<f32> = times(seconds + 0.5)
        .map(|_| {
            swell += (rng.range(0.2, 1.8) - swell) * 0.0012;
            filter.step(rng.white(), 380.0, 0.7).low * swell * 0.9
        })
        .collect();
    let mut sound = close_loop(roar, samples(seconds));
    for _ in 0..90 {
        let tone = rng.range(1100.0, 4800.0);
        let length = rng.range(0.001, 0.006);
        let mut filter = Filter::default();
        let crackle: Vec<f32> = times(length * 6.0)
            .map(|t| filter.step(rng.white(), tone, 1.6).band * hit(t, 0.0003, length) * 2.0)
            .collect();
        add_wrapped(
            &mut sound,
            &crackle,
            rng.range(0.0, seconds),
            rng.range(0.1, 0.9).powi(2),
        );
    }
    sound
}

/// Wind, dessen Stärke und Tonhöhe langsam wandern. `howl` lässt ihn pfeifen.
fn wind(seed: u32, seconds: f32, tone: f32, howl: f32) -> Vec<f32> {
    let mut rng = Rng::new(seed);
    let (mut low, mut whistle) = (Filter::default(), Filter::default());
    let shift = rng.range(0.0, 1.0);
    let sound = times(seconds + 2.0)
        .map(|t| {
            // Ganze Schwingungen je Durchlauf, damit die Böen an der Naht zusammenpassen
            let gust = 0.5
                + 0.28 * sine(t / seconds + shift, 2.0)
                + 0.17 * sine(t / seconds + shift * 0.7, 5.0)
                + 0.05 * sine(t / seconds, 11.0);
            let base = low.step(rng.white(), tone * (0.6 + gust), 0.7).low * (0.35 + gust);
            let pipe = whistle
                .step(rng.white(), tone * (1.6 + gust * 1.5), 9.0)
                .band
                * gust
                * gust
                * howl;
            base + pipe
        })
        .collect();
    close_loop(sound, samples(seconds))
}

fn chirp(rng: &mut Rng, base: f32) -> Vec<f32> {
    let mut song = vec![0.0; samples(1.1)];
    let bend = rng.range(-0.25, 0.35);
    let pause = rng.range(0.09, 0.17);
    for i in 0..rng.range(2.0, 6.9) as usize {
        let pitch = base * rng.range(0.92, 1.08);
        let length = rng.range(0.035, 0.075);
        let mut phase = 0.0;
        let note: Vec<f32> = times(length)
            .map(|t| {
                let share = t / length;
                phase += pitch * (1.0 + bend * share) / RATE;
                sine(phase, 1.0) * (std::f32::consts::PI * share).sin().powi(2)
            })
            .collect();
        add(&mut song, &note, i as f32 * pause, rng.range(0.6, 1.0));
    }
    song
}

/// Eine Möwe ruft ein paarmal, jeder Ruf fällt ab.
fn gull(rng: &mut Rng) -> Vec<f32> {
    let mut song = vec![0.0; samples(2.4)];
    let base = rng.range(1050.0, 1450.0);
    for i in 0..rng.range(2.0, 5.9) as usize {
        let length = rng.range(0.2, 0.34);
        let mut phase = 0.0;
        let cry: Vec<f32> = times(length)
            .map(|t| {
                let share = t / length;
                phase += base * (1.28 - 0.5 * share + 0.03 * sine(t, 31.0)) / RATE;
                let voice =
                    sine(phase, 1.0) * 0.6 + sine(phase, 2.0) * 0.3 + sine(phase, 3.0) * 0.16;
                voice * (std::f32::consts::PI * share.sqrt()).sin().max(0.0)
            })
            .collect();
        add(&mut song, &cry, i as f32 * 0.38, rng.range(0.6, 1.0));
    }
    song
}

/// Brandung: Vier Wellen je Durchlauf laufen auf, brechen und ziehen sich zurück.
fn surf(sound: &mut [f32], seconds: f32) {
    let mut rng = Rng::new(77);
    let mut low = Filter::default();
    for (i, value) in sound.iter_mut().enumerate() {
        let beat = (i as f32 / RATE / seconds * 4.0).fract();
        let rise = (beat / 0.35).min(1.0).powi(3) * (1.0 - ((beat - 0.35) / 0.65).max(0.0)).powi(2);
        let hiss = low.step(rng.white(), 700.0 + 2600.0 * rise, 0.7).low;
        *value = *value * 0.5 + hiss * (0.12 + rise * 0.75);
    }
}

/// Werksgelände: Brummen von Transformatoren, Lüfter und ab und zu ein Schlag auf Stahl
fn works(sound: &mut [f32], seconds: f32) {
    let mut rng = Rng::new(78);
    for (i, value) in sound.iter_mut().enumerate() {
        let t = i as f32 / RATE;
        let hum =
            sine(t, 50.0) * 0.5 + sine(t, 100.0) + sine(t, 150.0) * 0.3 + sine(t, 300.0) * 0.12;
        *value = *value * 0.8 + hum * 0.055 * (0.8 + 0.2 * sine(t, 1.0 / 6.0));
    }
    for _ in 0..5 {
        let pitch = rng.range(280.0, 620.0);
        let blow: Vec<f32> = times(1.6)
            .map(|t| {
                let ring =
                    sine(t, pitch) + sine(t, pitch * 2.76) * 0.6 + sine(t, pitch * 5.4) * 0.3;
                ring * (-t * 4.5).exp() * (t * 400.0).min(1.0)
            })
            .collect();
        let (at, loud) = (rng.range(0.0, seconds), rng.range(0.02, 0.06));
        add_wrapped(sound, &blow, at, loud);
    }
}

/// Hintergrund einer Landschaft: Wind, dazu Vögel, Grillen, Brandung oder Maschinen.
fn ambience(name: &str) -> Vec<f32> {
    let seconds = 12.0;
    let (seed, tone, howl, birds, crickets) = match name {
        "temperate" => (21, 420.0, 0.0, 13, 0.0),
        "steppe" => (22, 480.0, 0.25, 5, 0.035),
        "desert" => (23, 560.0, 0.6, 0, 0.0),
        "coast" => (25, 500.0, 0.2, 0, 0.0),
        "alpine" => (26, 400.0, 0.9, 4, 0.0),
        "industrial" => (27, 260.0, 0.1, 2, 0.0),
        "suburb" => (28, 400.0, 0.0, 19, 0.0),
        _ => (24, 380.0, 2.2, 0, 0.0),
    };
    let mut sound = wind(seed, seconds, tone, howl);
    scale_to(&mut sound, 0.7);
    let mut rng = Rng::new(seed + 40);
    match name {
        "coast" => {
            surf(&mut sound, seconds);
            scale_to(&mut sound, 0.7);
            for _ in 0..4 {
                let song = gull(&mut rng);
                let (at, loud) = (rng.range(0.0, seconds), rng.range(0.03, 0.1));
                add_wrapped(&mut sound, &song, at, loud);
            }
        }
        "industrial" => works(&mut sound, seconds),
        _ => {}
    }
    for _ in 0..birds {
        let base = rng.range(2600.0, 5200.0);
        let song = chirp(&mut rng, base);
        add_wrapped(
            &mut sound,
            &song,
            rng.range(0.0, seconds),
            rng.range(0.03, 0.13),
        );
    }
    if crickets > 0.0 {
        for (i, value) in sound.iter_mut().enumerate() {
            let t = i as f32 / RATE;
            // Drei kurze Zirper, dann Pause
            let beat = (t * 2.5).fract() * 6.0;
            let pulse = if beat < 3.0 {
                (std::f32::consts::PI * beat.fract()).sin().powi(2)
            } else {
                0.0
            };
            *value += sine(t, 4350.0) * pulse * crickets * (0.7 + 0.3 * sine(t, 1.0 / 6.0));
        }
    }
    sound
}

pub fn all() -> Vec<(String, Vec<f32>)> {
    let mut sounds = vec![
        ("engine".into(), engine()),
        ("tracks".into(), tracks()),
        ("rotor".into(), rotor()),
        ("drone".into(), drone()),
        ("fire".into(), fire()),
        ("plane".into(), plane()),
        ("jet".into(), jet()),
        ("pump".into(), pump()),
        ("train".into(), train()),
    ];
    for name in [
        "temperate",
        "steppe",
        "desert",
        "arctic",
        "coast",
        "alpine",
        "industrial",
        "suburb",
    ] {
        sounds.push((format!("ambience_{name}"), ambience(name)));
    }
    sounds
}
