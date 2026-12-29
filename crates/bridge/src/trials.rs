// SPDX-License-Identifier: GPL-3.0-or-later
//! Probepartien auf einer eigenen Karte. Sie laufen neben der Anzeige in eigenen Threads.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

use rts_sim::survey::trial;
use rts_sim::{Rules, Scenario};

/// Laufende oder beendete Probepartien. Fällt das letzte Handle weg, hören die Threads auf.
pub struct Trials {
    shared: Arc<Shared>,
    pub total: u32,
}

struct Shared {
    next: AtomicU32,
    is_stopped: AtomicBool,
    tally: Mutex<Tally>,
}

#[derive(Clone, Debug, Default)]
pub struct Tally {
    pub played: u32,
    pub undecided: u32,
    /// Siege je Startplatz
    pub wins: Vec<u32>,
    /// Weshalb keine Partie zustande kam
    pub error: String,
}

impl Trials {
    /// Benutzt höchstens die Hälfte der Kerne, damit der Rechner bedienbar bleibt.
    pub fn start(
        rules: &Arc<Rules>,
        scenario: &Scenario,
        map: &str,
        places: usize,
        total: u32,
    ) -> Self {
        let shared = Arc::new(Shared {
            next: AtomicU32::new(0),
            is_stopped: AtomicBool::new(false),
            tally: Mutex::new(Tally {
                wins: vec![0; places],
                ..Tally::default()
            }),
        });
        let cores = thread::available_parallelism().map_or(2, |n| n.get());
        for _ in 0..(cores / 2).clamp(1, total.max(1) as usize) {
            let (shared, rules) = (shared.clone(), rules.clone());
            let (scenario, map) = (scenario.clone(), map.to_owned());
            thread::spawn(move || shared.work(&rules, &scenario, &map, total));
        }
        Self { shared, total }
    }

    pub fn tally(&self) -> Tally {
        self.shared
            .tally
            .lock()
            .map_or_else(|broken| broken.into_inner().clone(), |tally| tally.clone())
    }
}

impl Drop for Trials {
    fn drop(&mut self) {
        self.shared.is_stopped.store(true, Ordering::Relaxed);
    }
}

impl Shared {
    fn work(&self, rules: &Arc<Rules>, scenario: &Scenario, map: &str, total: u32) {
        let goes_on = || !self.is_stopped.load(Ordering::Relaxed);
        while goes_on() {
            let number = self.next.fetch_add(1, Ordering::Relaxed);
            if number >= total {
                return;
            }
            let result = trial(rules, scenario, map, number, goes_on);
            let Ok(mut tally) = self.tally.lock() else {
                return;
            };
            match result {
                Ok(_) if !goes_on() => return,
                Ok(winner) => {
                    tally.played += 1;
                    match winner.and_then(|place| tally.wins.get_mut(place)) {
                        Some(wins) => *wins += 1,
                        None => tally.undecided += 1,
                    }
                }
                Err(error) => {
                    tally.error = error.to_string();
                    self.is_stopped.store(true, Ordering::Relaxed);
                }
            }
        }
    }
}
