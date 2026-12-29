// SPDX-License-Identifier: GPL-3.0-or-later
//! Vermisst Karten und trägt Probepartien darauf aus.

use std::error::Error;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;

use rts_sim::survey::{Prospect, is_lopsided, survey, trial};
use rts_sim::{Rules, Scenario};

/// Gibt aus, was an den Karten nicht stimmt und wie weit es jeder Startplatz hat. Danach spielt der Computer
/// `matches` Partien, jeder für sich. `maps` sind Name und Text.
pub fn run(
    rules: &Arc<Rules>,
    scenario: &Scenario,
    maps: &[(String, String)],
    matches: u32,
) -> Result<(), Box<dyn Error>> {
    let mut is_sound = true;
    for (name, text) in maps {
        let survey = survey(rules, text, &scenario.base);
        println!("# {name}, {} Startplätze", survey.prospects.len());
        for remark in &survey.remarks {
            let at = remark.at.map(|at| {
                let cell = |metres| metres / rts_sim::map::CELL_SIZE;
                format!(
                    " (Zelle {}, {})",
                    cell(at.x.to_num::<i32>()),
                    cell(at.y.to_num())
                )
            });
            let kind = if remark.is_fatal { "Fehler" } else { "Hinweis" };
            println!("  {kind}: {}{}", remark.text, at.unwrap_or_default());
        }
        is_sound &= survey.remarks.is_empty();
        type Column = (&'static str, fn(&Prospect) -> Option<u32>);
        let columns: [Column; 6] = [
            ("Lager", |p| p.depot),
            ("2. Lager", |p| p.next_depot),
            ("Ölfeld", |p| p.oil),
            ("zivil", |p| p.landmark),
            ("Gegner", |p| p.enemy),
            ("Bauland", |p| Some(p.room)),
        ];
        for (title, value) in columns {
            print!("  {title:9}");
            for prospect in &survey.prospects {
                print!(
                    "{:>6}",
                    value(prospect).map_or("–".into(), |v| v.to_string())
                );
            }
            println!();
        }
        if matches > 0 && survey.is_playable() {
            play(rules, scenario, text, survey.prospects.len(), matches)?;
        }
    }
    if is_sound {
        return Ok(());
    }
    Err("Nicht alle Karten sind in Ordnung.".into())
}

fn play(
    rules: &Arc<Rules>,
    scenario: &Scenario,
    text: &str,
    places: usize,
    matches: u32,
) -> Result<(), Box<dyn Error>> {
    let next = AtomicU32::new(0);
    let wins = Mutex::new(vec![0; places]);
    let failure = Mutex::new(None);
    let work = || {
        loop {
            let number = next.fetch_add(1, Ordering::Relaxed);
            if number >= matches {
                return;
            }
            match trial(rules, scenario, text, number, || true) {
                Ok(Some(place)) => wins.lock().unwrap()[place] += 1,
                Ok(None) => {}
                Err(error) => *failure.lock().unwrap() = Some(error),
            }
        }
    };
    let start = Instant::now();
    std::thread::scope(|scope| {
        for _ in 0..std::thread::available_parallelism().map_or(1, usize::from) {
            scope.spawn(work);
        }
    });
    if let Some(error) = failure.into_inner().unwrap() {
        return Err(error.into());
    }
    let wins = wins.into_inner().unwrap();
    print!("  {:9}", "Siege");
    for won in &wins {
        print!("{won:>6}");
    }
    let decided: u32 = wins.iter().sum();
    let verdict = if is_lopsided(&wins) {
        ", ungleich verteilt"
    } else {
        ""
    };
    println!(
        "\n  {decided} von {matches} Partien entschieden, {:.0} s{verdict}",
        start.elapsed().as_secs_f32()
    );
    Ok(())
}
