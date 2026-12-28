// SPDX-License-Identifier: GPL-3.0-or-later
//! Berechnet alle Klänge des Spiels: `cargo run --release -- ../../game/assets/sounds`

mod battle;
mod dsp;
mod loops;
mod props;
mod signals;

use std::path::Path;

fn main() {
    let folder = std::env::args().nth(1).expect("Zielordner angeben");
    let folder = Path::new(&folder);
    std::fs::create_dir_all(folder).expect("Zielordner anlegen");
    let once = battle::all()
        .into_iter()
        .chain(signals::all())
        .chain(props::once());
    let once = once.map(|(name, sound)| (name, sound, false));
    let looped = loops::all().into_iter().chain(props::looped());
    let looped = looped.map(|(name, s)| (name, s, true));
    for (name, mut sound, is_loop) in once.chain(looped) {
        if is_loop {
            // Ein Gleichanteil knackt beim Ein- und Ausschalten.
            let mean = sound.iter().sum::<f32>() / sound.len() as f32;
            sound.iter_mut().for_each(|value| *value -= mean);
        }
        dsp::scale_to(&mut sound, 0.9);
        dsp::write(&folder.join(format!("{name}.wav")), &sound, is_loop);
        println!("{name}: {:.2} s", sound.len() as f32 / dsp::RATE);
    }
}
