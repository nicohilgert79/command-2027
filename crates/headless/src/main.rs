// SPDX-License-Identifier: GPL-3.0-or-later
//! Lässt Gefechte ohne Grafik laufen.
//!
//! `determinism` gibt regelmäßig die Prüfsumme des Spielzustands aus. Die Ausgabe muss auf
//! Windows, macOS und Linux Zeichen für Zeichen gleich sein; die CI vergleicht sie.

mod survey;

use std::error::Error;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;

use rts_sim::map::Facing;
use rts_sim::rng::Rng;
use rts_sim::rules::{Faction, Role, RuleFiles};
use rts_sim::{
    Command, Computer, Difficulty, EntityId, Map, Opponent, PlayerCommand, PlayerId, Rules,
    Scenario, TICKS_PER_SECOND, Vec2, World,
};

const USAGE: &str = "\
Aufruf: rts-headless <determinism|bench|duel|survey> [Optionen]

  determinism     Prüfsummen für alle Fraktionspaarungen ausgeben
  bench           Rechenzeit pro Tick messen
  duel            Siegquoten der Fraktionen, wenn der Computer gegen sich selbst spielt,
                  auf allen Karten für zwei
  survey          Karten prüfen: Fehler, Wege jedes Startplatzes und mit `--matches` auch
                  Siege je Startplatz

  --data PFAD     Verzeichnis mit den Spieldaten (Vorgabe: game/data)
  --map NAME      Nur diese Karte benutzen, auch als Pfad einer Datei (Vorgabe: reihum alle)
  --ticks ZAHL    Länge jeder Partie (Vorgabe: 6000)
  --units ZAHL    Einheiten je Rolle und Spieler (Vorgabe: 3)
  --matches ZAHL  Partien je Paarung, Startplatz und Schwierigkeitsgrad bei duel (Vorgabe: 50),
                  Partien je Karte bei survey (Vorgabe: 0)
  --level NAME    Bei duel nur diesen Schwierigkeitsgrad spielen (Vorgabe: alle)
  --seed ZAHL     Erste Zufallszahl bei duel, für eine unabhängige Stichprobe (Vorgabe: 0)";

struct Options {
    mode: String,
    data: PathBuf,
    map: Option<String>,
    ticks: u32,
    units: u32,
    matches: Option<u64>,
    level: Option<Difficulty>,
    seed: u64,
}

fn main() -> ExitCode {
    let result = parse_options().and_then(|options| match options.mode.as_str() {
        "determinism" => determinism(&options),
        "bench" => bench(&options),
        "duel" => duel(&options),
        "survey" => check_maps(&options),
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
        map: None,
        ticks: 6000,
        units: 3,
        matches: None,
        level: None,
        seed: 0,
    };
    while let Some(name) = args.next() {
        let value = args.next().ok_or(format!("{name}: Wert fehlt"))?;
        match name.as_str() {
            "--data" => options.data = value.into(),
            "--map" => options.map = Some(value),
            "--ticks" => options.ticks = value.parse()?,
            "--units" => options.units = value.parse()?,
            "--matches" => options.matches = Some(value.parse::<u64>()?.max(1)),
            "--level" => {
                let level = Difficulty::ALL.into_iter().find(|d| d.name() == value);
                options.level = Some(level.ok_or(format!("Schwierigkeitsgrad {value} fehlt"))?);
            }
            "--seed" => options.seed = value.parse()?,
            _ => return Err(format!("unbekannte Option {name}\n\n{USAGE}").into()),
        }
    }
    Ok(options)
}

fn read(data: &Path, file: &str) -> Result<String, Box<dyn Error>> {
    let path = data.join(file);
    std::fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()).into())
}

/// Name und Text aller Karten, nach Namen geordnet.
fn read_maps(options: &Options) -> Result<Vec<(String, String)>, Box<dyn Error>> {
    if let Some(path) = options.map.as_ref().filter(|m| m.contains('/')) {
        return Ok(vec![(path.clone(), read(Path::new(""), path)?)]);
    }
    let folder = options.data.join("maps");
    let mut names = Vec::new();
    for entry in std::fs::read_dir(&folder).map_err(|e| format!("{}: {e}", folder.display()))? {
        let path = entry?.path();
        let name = path.file_stem().unwrap_or_default().to_string_lossy();
        if options.map.as_ref().is_none_or(|wanted| *wanted == name) {
            names.push(name.into_owned());
        }
    }
    if names.is_empty() {
        return Err("Karte nicht gefunden".into());
    }
    names.sort_unstable();
    let load = |name: String| {
        let text = read(&options.data, &format!("maps/{name}.txt"))?;
        Ok((name, text))
    };
    names.into_iter().map(load).collect()
}

struct Setup {
    rules: Arc<Rules>,
    maps: Vec<Map>,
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
            rules: Arc::new(Rules::from_ron(&RuleFiles {
                units: &read(data, "units.ron")?,
                weapons: &read(data, "weapons.ron")?,
                damage: &read(data, "damage.ron")?,
                structures: &read(data, "structures.ron")?,
                upgrades: &read(data, "upgrades.ron")?,
                terrain: &read(data, "terrain.ron")?,
                ranks: &read(data, "ranks.ron")?,
                landmarks: &read(data, "landmarks.ron")?,
                houses: &read(data, "houses.ron")?,
                projects: &read(data, "projects.ron")?,
            })?),
            maps: read_maps(options)?
                .iter()
                .map(|(_, text)| Map::from_text(text))
                .collect::<Result<_, _>>()?,
            scenario,
        })
    }

    fn world(&self, players: [Faction; 2], seed: u64) -> Result<World, Box<dyn Error>> {
        let map = &self.maps[seed as usize % self.maps.len()];
        self.start(map, &players, seed)
    }

    /// Partie auf dieser Karte, jeder für sich
    fn start(&self, map: &Map, players: &[Faction], seed: u64) -> Result<World, Box<dyn Error>> {
        let mut scenario = self.scenario.clone();
        scenario.players = players.to_vec();
        scenario.seed = seed;
        Ok(World::new(self.rules.clone(), map.clone(), &scenario)?)
    }

    /// Auf der größten Karte spielen so viele Computer, wie dort Platz haben.
    fn crowd(&self) -> Result<(World, Vec<Computer>), Box<dyn Error>> {
        let maps = self.maps.iter();
        let map = maps.max_by_key(|m| m.starts().len());
        let map = map.ok_or("Karte nicht gefunden")?;
        let count = map.starts().len();
        let players: Vec<Faction> = Faction::ALL.into_iter().cycle().take(count).collect();
        let mut world = self.start(map, &players, 1)?;
        let computers = (0..count as u8).map(PlayerId);
        let computers = computers.map(|p| Opponent::from(Difficulty::Elite).join(&mut world, p, 1));
        let computers = computers.collect();
        Ok((world, computers))
    }
}

/// Ein Spieler, der wahllos, aber wiederholbar Befehle gibt.
struct RandomPlayer {
    id: PlayerId,
    rng: Rng,
}

impl RandomPlayer {
    fn pair(seed: u64) -> [Self; 2] {
        [0, 1].map(|id| Self {
            id: PlayerId(id),
            rng: Rng::new(seed * 2 + u64::from(id)),
        })
    }

    fn command(&mut self, world: &World) -> PlayerCommand {
        // Zuerst die Wirtschaft, sonst kämen Produktion und Verkauf kaum einmal vor.
        let command = match self.rng.below(3) {
            0 => self.order_army(world),
            1 => self.build(world),
            _ => self.manage(world),
        };
        PlayerCommand {
            player: self.id,
            command,
        }
    }

    fn pick<T>(&mut self, items: &[T]) -> Option<usize> {
        let count = items.len() as u32;
        (count > 0).then(|| self.rng.below(count) as usize)
    }

    fn units(&self, world: &World, wanted: impl Fn(Role) -> bool) -> Vec<EntityId> {
        let units = world.units().iter().filter(|u| u.owner == self.id);
        units
            .filter(|u| wanted(world.rules().units[u.kind].role))
            .map(|u| u.id)
            .collect()
    }

    fn structures(&self, world: &World) -> Vec<EntityId> {
        let structures = world.structures().iter().filter(|s| s.owner == self.id);
        structures.map(|s| s.id).collect()
    }

    fn position(&mut self, world: &World) -> Vec2 {
        let map = world.map();
        let mut metres = |cells: i32| {
            let metres = cells * rts_sim::map::CELL_SIZE;
            self.rng.below(metres as u32) as i32
        };
        Vec2::from_metres(metres(map.width()), metres(map.height()))
    }

    fn order_army(&mut self, world: &World) -> Command {
        let mut units = self.units(world, |role| {
            !matches!(role, Role::Engineer | Role::SupplyTruck)
        });
        units.retain(|_| self.rng.below(3) > 0);
        let foreign_units = world.units().iter().filter(|u| u.owner != self.id);
        let foreign_structures = world.structures().iter().filter(|s| s.owner != self.id);
        let targets: Vec<EntityId> = foreign_units
            .map(|u| u.id)
            .chain(foreign_structures.map(|s| s.id))
            .collect();
        let kind = self.rng.below(10);
        let landmarks = world.landmarks();
        let goal = self.pick(landmarks).filter(|_| self.rng.below(6) == 0);
        if let Some(landmark) = goal.map(|i| &landmarks[i]) {
            let to = landmark.approach(self.position(world));
            return Command::Move {
                units,
                to,
                attack: false,
            };
        }
        match self.pick(&targets) {
            _ if kind == 0 => Command::Stop { units },
            Some(index) if kind < 4 => Command::Attack {
                units,
                target: targets[index],
            },
            _ => Command::Move {
                units,
                to: self.position(world),
                attack: kind > 5,
            },
        }
    }

    fn build(&mut self, world: &World) -> Command {
        let units = self.units(world, |role| role == Role::Engineer);
        let structures = self.structures(world);
        if let Some(index) = self.pick(&structures).filter(|_| self.rng.below(3) == 0) {
            let structure = structures[index];
            return Command::Work { units, structure };
        }
        let is_well = |id: &EntityId| {
            let structure = world.structure(*id);
            structure.is_some_and(|s| world.rules().structures[s.kind].well.is_some())
        };
        let wells: Vec<EntityId> = structures.into_iter().filter(is_well).collect();
        if let Some(index) = self.pick(&wells).filter(|_| self.rng.below(3) == 0) {
            let structure = wells[index];
            return Command::Pipeline { structure };
        }
        let kind = self.rng.below(world.rules().structures.len() as u32) as usize;
        // Ein paar Versuche, damit oft genug ein zulässiger Bauplatz dabei ist
        let mut at = self.position(world);
        if world.rules().structures[kind].well.is_some() {
            let fields = world.map().oil_fields();
            at = self.pick(fields).map_or(at, |i| fields[i]);
        }
        let facing = Facing::ALL[self.rng.below(4) as usize];
        for _ in 0..20 {
            if world.placement(self.id, kind, at, facing).is_ok() {
                break;
            }
            at = self.position(world);
        }
        Command::Build {
            units,
            kind,
            at,
            facing,
        }
    }

    fn manage(&mut self, world: &World) -> Command {
        let structures = self.structures(world);
        let Some(index) = self.pick(&structures) else {
            return self.order_army(world);
        };
        let structure = structures[index];
        let kinds: Vec<usize> = world
            .structure(structure)
            .map_or(Vec::new(), |s| world.products(s).collect());
        let product = self.pick(&kinds).map(|i| kinds[i]);
        match (self.rng.below(12), product) {
            (0, _) => Command::Sell { structure },
            (1, _) => Command::Cancel {
                structure,
                index: 0,
            },
            (2, _) => Command::Rally {
                structure,
                to: self.position(world),
            },
            (3, _) => Command::Extend {
                structure,
                annex: self.rng.below(3) as usize,
            },
            (4..=9, Some(kind)) => Command::Produce { structure, kind },
            _ => {
                let depots = world.depots();
                let at = self.pick(depots).map_or(structure, |i| depots[i].id);
                let units = self.units(world, |role| role == Role::SupplyTruck);
                Command::Supply { units, at }
            }
        }
    }
}

/// Beide Spieler geben alle anderthalb Sekunden einen Befehl.
fn commands(players: &mut [RandomPlayer; 2], world: &World) -> Vec<PlayerCommand> {
    if !world.tick().is_multiple_of(45) {
        return Vec::new();
    }
    players.iter_mut().map(|p| p.command(world)).collect()
}

fn print_hashes(
    mut world: World,
    ticks: u32,
    mut commands: impl FnMut(&World) -> Vec<PlayerCommand>,
) {
    while world.tick() < ticks {
        let commands = commands(&world);
        world.step(&commands);
        if world.tick().is_multiple_of(100) {
            println!(
                "{:5} {:016x} {:3} {:3}",
                world.tick(),
                world.state_hash(),
                world.units().len(),
                world.structures().len()
            );
        }
    }
}

fn determinism(options: &Options) -> Result<(), Box<dyn Error>> {
    let setup = Setup::load(options)?;
    let mut seed = 0;
    for (i, a) in Faction::ALL.into_iter().enumerate() {
        for b in Faction::ALL.into_iter().skip(i + 1) {
            seed += 1;
            let mut players = RandomPlayer::pair(seed);
            println!("# {} gegen {}, Zufall", a.name(), b.name());
            print_hashes(setup.world([a, b], seed)?, options.ticks, |world| {
                commands(&mut players, world)
            });
            let mut world = setup.world([a, b], seed)?;
            let mut computers = [0, 1]
                .map(PlayerId)
                .map(|player| Opponent::from(Difficulty::Elite).join(&mut world, player, seed));
            println!("# {} gegen {}, Computer", a.name(), b.name());
            print_hashes(world, options.ticks, |world| decide(&mut computers, world));
        }
    }
    let (world, mut computers) = setup.crowd()?;
    println!("# {} Spieler, Computer", computers.len());
    print_hashes(world, options.ticks, |world| decide(&mut computers, world));
    Ok(())
}

fn decide(computers: &mut [Computer], world: &World) -> Vec<PlayerCommand> {
    let commands = computers.iter_mut().flat_map(|c| c.commands(world));
    commands.collect()
}

fn check_maps(options: &Options) -> Result<(), Box<dyn Error>> {
    let setup = Setup::load(options)?;
    let scenario = Scenario::from_ron(&read(&options.data, "skirmish.ron")?)?;
    let matches = options.matches.unwrap_or(0) as u32;
    survey::run(&setup.rules, &scenario, &read_maps(options)?, matches)
}

/// Siegquoten, wenn der Computer gegen sich selbst spielt. Jede Paarung spielt gleich oft auf
/// beiden Startplätzen.
fn duel(options: &Options) -> Result<(), Box<dyn Error>> {
    let mut setup = Setup::load(options)?;
    // Hier zählt die Startaufstellung des Szenarios, nicht `--units`.
    setup.scenario = Scenario::from_ron(&read(&options.data, "skirmish.ron")?)?;
    if options.map.is_none() {
        // Auf großen Karten lägen zwei Startplätze nebeneinander.
        setup.maps.retain(|map| map.starts().len() == 2);
    }
    let matches = options.matches.unwrap_or(50);
    let factions = 0..Faction::ALL.len();
    let pairs: Vec<[usize; 2]> = factions
        .clone()
        .flat_map(|a| factions.clone().map(move |b| [a, b]))
        .filter(|[a, b]| a != b)
        .collect();
    let levels = Difficulty::ALL.into_iter();
    for difficulty in levels.filter(|d| options.level.is_none_or(|level| level == *d)) {
        let next = AtomicUsize::new(0);
        // wins[a][b]: Siege von a gegen b
        let wins = Mutex::new([[0; Faction::ALL.len()]; Faction::ALL.len()]);
        let minutes = Mutex::new(Vec::new());
        let work = || {
            loop {
                let job = next.fetch_add(1, Ordering::Relaxed);
                let round = (job / pairs.len()) as u64;
                if round >= matches {
                    return;
                }
                let seed = options.seed + round;
                let [a, b] = pairs[job % pairs.len()];
                let world = setup.world([a, b].map(|f| Faction::ALL[f]), seed);
                let world = world.expect("Szenario ist schon geprüft");
                let (winner, ticks) = play_out(world, difficulty, seed);
                minutes
                    .lock()
                    .unwrap()
                    .push(ticks / (60 * TICKS_PER_SECOND));
                match winner {
                    Some(PlayerId(0)) => wins.lock().unwrap()[a][b] += 1,
                    Some(_) => wins.lock().unwrap()[b][a] += 1,
                    None => {}
                }
            }
        };
        std::thread::scope(|scope| {
            for _ in 0..std::thread::available_parallelism().map_or(1, usize::from) {
                scope.spawn(work);
            }
        });

        let wins = wins.into_inner().unwrap();
        print!("{:10}", difficulty.name());
        for faction in Faction::ALL {
            print!("{:>10}", faction.name());
        }
        println!("{:>10}", "alle");
        for (a, faction) in Faction::ALL.iter().enumerate() {
            print!("{:10}", faction.name());
            for (b, count) in wins[a].iter().enumerate() {
                if a == b {
                    print!("{:>10}", "–");
                } else {
                    print!("{:>8} %", 100 * count / (2 * matches));
                }
            }
            let opponents = Faction::ALL.len() as u64 - 1;
            let total: u64 = wins[a].iter().sum();
            println!("{:>8} %", 100 * total / (2 * matches * opponents));
        }
        let mut minutes = minutes.into_inner().unwrap();
        minutes.sort_unstable();
        let share = |percent: usize| minutes[(minutes.len() - 1) * percent / 100];
        println!(
            "Dauer: die Hälfte der Partien endet nach {} min, 90 % nach {} min\n",
            share(50),
            share(90)
        );
    }
    Ok(())
}

/// Spielt eine Partie zwischen zwei Computern zu Ende. Beide setzen zufällig, aber wiederholbar
/// bis zu sechs Sekunden aus. Sonst liefe jede Partie fast gleich ab, und ein paar Ticks beim
/// Aufbau entschieden darüber, wer immer gewinnt. Liefert den Sieger und die Dauer in Ticks.
fn play_out(mut world: World, difficulty: Difficulty, seed: u64) -> (Option<PlayerId>, u32) {
    const LIMIT: u32 = 40 * 60 * TICKS_PER_SECOND;
    let mut rng = Rng::new(seed);
    let mut computers = [0, 1]
        .map(PlayerId)
        .map(|player| Opponent::from(difficulty).join(&mut world, player, rng.next_u64()));
    let mut paused_until = [0; 2];
    while world.winner().is_none() && world.tick() < LIMIT {
        if world.tick().is_multiple_of(3 * TICKS_PER_SECOND) {
            for until in &mut paused_until {
                if rng.below(3) == 0 {
                    *until = world.tick() + rng.below(6 * TICKS_PER_SECOND);
                }
            }
        }
        let mut commands = Vec::new();
        for (computer, until) in computers.iter_mut().zip(paused_until) {
            if world.tick() >= until {
                commands.extend(computer.commands(&world));
            }
        }
        world.step(&commands);
    }
    (world.winner(), world.tick())
}

fn bench(options: &Options) -> Result<(), Box<dyn Error>> {
    let setup = Setup::load(options)?;
    let world = setup.world([Faction::Usa, Faction::China], 1)?;
    let mut players = RandomPlayer::pair(1);
    measure(world, options.ticks, |world| commands(&mut players, world));
    let (world, mut computers) = setup.crowd()?;
    print!("{} Computer: ", computers.len());
    measure(world, options.ticks, |world| decide(&mut computers, world));
    Ok(())
}

/// Misst die Rechenzeit der Simulation und die der Spieler, getrennt voneinander.
fn measure(mut world: World, ticks: u32, mut commands: impl FnMut(&World) -> Vec<PlayerCommand>) {
    let count = world.units().len();
    let mut steps = Vec::new();
    let mut thoughts = Vec::new();
    while world.tick() < ticks {
        let start = Instant::now();
        let commands = commands(&world);
        thoughts.push((start.elapsed(), world.tick()));
        let start = Instant::now();
        world.step(&commands);
        steps.push((start.elapsed(), world.tick()));
    }
    println!(
        "{count} Einheiten zu Beginn, {} am Ende, {} Ticks",
        world.units().len(),
        steps.len()
    );
    for (title, mut times) in [("Simulation", steps), ("Spieler", thoughts)] {
        times.sort_unstable();
        let total: std::time::Duration = times.iter().map(|(time, _)| time).sum();
        let (longest, tick) = times[times.len() - 1];
        println!(
            "  {title}: Mittel {:?}, 99 % unter {:?}, Maximum {longest:?} in Tick {tick}",
            total / times.len() as u32,
            times[times.len() * 99 / 100].0,
        );
    }
}
