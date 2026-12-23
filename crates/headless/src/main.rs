// SPDX-License-Identifier: GPL-3.0-or-later
//! Lässt Gefechte ohne Grafik laufen.
//!
//! `determinism` gibt regelmäßig die Prüfsumme des Spielzustands aus. Die Ausgabe muss auf
//! Windows, macOS und Linux Zeichen für Zeichen gleich sein; die CI vergleicht sie.

use std::error::Error;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Arc;
use std::time::Instant;

use rts_sim::rng::Rng;
use rts_sim::rules::Faction;
use rts_sim::{Command, Map, PlayerCommand, PlayerId, Rules, Scenario, UnitId, Vec2, World};

const USAGE: &str = "\
Aufruf: rts-headless <determinism|bench> [Optionen]

  determinism     Prüfsummen für alle Fraktionspaarungen ausgeben
  bench           Rechenzeit pro Tick messen

  --data PFAD     Verzeichnis mit den Spieldaten (Vorgabe: game/data)
  --ticks ZAHL    Länge jeder Partie (Vorgabe: 3000)
  --units ZAHL    Einheiten je Rolle und Spieler (Vorgabe: 6)";

struct Options {
    mode: String,
    data: PathBuf,
    ticks: u32,
    units: u32,
}

fn main() -> ExitCode {
    let result = parse_options().and_then(|options| match options.mode.as_str() {
        "determinism" => determinism(&options),
        "bench" => bench(&options),
        other => Err(format!("unbekannter Modus „{other}“\n\n{USAGE}").into()),
    });
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("{error}");
            ExitCode::FAILURE
        }
    }
}

fn parse_options() -> Result<Options, Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let mut options = Options {
        mode: args.next().ok_or(USAGE)?,
        data: "game/data".into(),
        ticks: 3000,
        units: 6,
    };
    while let Some(name) = args.next() {
        let value = args.next().ok_or(format!("{name}: Wert fehlt"))?;
        match name.as_str() {
            "--data" => options.data = value.into(),
            "--ticks" => options.ticks = value.parse()?,
            "--units" => options.units = value.parse()?,
            _ => return Err(format!("unbekannte Option {name}\n\n{USAGE}").into()),
        }
    }
    Ok(options)
}

fn read(data: &Path, file: &str) -> Result<String, Box<dyn Error>> {
    let path = data.join(file);
    std::fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()).into())
}

struct Setup {
    rules: Arc<Rules>,
    map: Arc<Map>,
    scenario: Scenario,
}

impl Setup {
    fn load(options: &Options) -> Result<Self, Box<dyn Error>> {
        let data = &options.data;
        let mut scenario = Scenario::from_ron(&read(data, "skirmish.ron")?)?;
        for squad in &mut scenario.army {
            squad.count = options.units;
        }
        Ok(Self {
            rules: Arc::new(Rules::from_ron(
                &read(data, "units.ron")?,
                &read(data, "weapons.ron")?,
                &read(data, "damage.ron")?,
            )?),
            map: Arc::new(Map::from_text(&read(
                data,
                &format!("maps/{}.txt", scenario.map),
            )?)?),
            scenario,
        })
    }

    fn world(&self, players: [Faction; 2], seed: u64) -> Result<World, Box<dyn Error>> {
        let mut scenario = self.scenario.clone();
        scenario.players = players.to_vec();
        scenario.seed = seed;
        Ok(World::new(self.rules.clone(), self.map.clone(), &scenario)?)
    }
}

/// Ein Spieler, der wahllos, aber wiederholbar Befehle gibt.
fn random_command(world: &World, rng: &mut Rng) -> PlayerCommand {
    let player = PlayerId(rng.below(2) as u8);
    let pick = |mine: bool| -> Vec<UnitId> {
        let units = world.units().iter();
        units
            .filter(|u| (u.owner == player) == mine)
            .map(|u| u.id)
            .collect()
    };
    let mut units = pick(true);
    let enemies = pick(false);
    units.retain(|_| rng.below(3) > 0);
    let metres = |cells: i32| cells as u32 * rts_sim::map::CELL_SIZE as u32;
    let command = match rng.below(10) {
        0 => Command::Stop { units },
        1..=3 if !enemies.is_empty() => Command::Attack {
            units,
            target: enemies[rng.below(enemies.len() as u32) as usize],
        },
        kind => Command::Move {
            units,
            to: Vec2::from_metres(
                rng.below(metres(world.map().width())) as i32,
                rng.below(metres(world.map().height())) as i32,
            ),
            attack: kind > 5,
        },
    };
    PlayerCommand { player, command }
}

fn determinism(options: &Options) -> Result<(), Box<dyn Error>> {
    let setup = Setup::load(options)?;
    let mut seed = 0;
    for (i, a) in Faction::ALL.into_iter().enumerate() {
        for b in Faction::ALL.into_iter().skip(i + 1) {
            seed += 1;
            let mut world = setup.world([a, b], seed)?;
            let mut rng = Rng::new(seed);
            println!("# {} gegen {}", a.name(), b.name());
            while world.tick() < options.ticks {
                let commands = if world.tick().is_multiple_of(45) {
                    vec![random_command(&world, &mut rng)]
                } else {
                    Vec::new()
                };
                world.step(&commands);
                if world.tick().is_multiple_of(100) {
                    println!(
                        "{:5} {:016x} {:3}",
                        world.tick(),
                        world.state_hash(),
                        world.units().len()
                    );
                }
            }
        }
    }
    Ok(())
}

fn bench(options: &Options) -> Result<(), Box<dyn Error>> {
    let setup = Setup::load(options)?;
    let mut world = setup.world([Faction::Usa, Faction::China], 1)?;
    let mut rng = Rng::new(1);
    let count = world.units().len();
    let mut times = Vec::new();
    while world.tick() < options.ticks {
        let commands = if world.tick().is_multiple_of(45) {
            vec![random_command(&world, &mut rng)]
        } else {
            Vec::new()
        };
        let start = Instant::now();
        world.step(&commands);
        times.push(start.elapsed());
    }
    times.sort_unstable();
    let total: std::time::Duration = times.iter().sum();
    println!(
        "{count} Einheiten zu Beginn, {} am Ende, {} Ticks: \
         Mittel {:?}, 99 % unter {:?}, Maximum {:?}",
        world.units().len(),
        times.len(),
        total / times.len() as u32,
        times[times.len() * 99 / 100],
        times[times.len() - 1]
    );
    Ok(())
}
