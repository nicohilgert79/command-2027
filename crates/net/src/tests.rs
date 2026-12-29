// SPDX-License-Identifier: GPL-3.0-or-later
//! Eine Runde ohne Netz und mit gestellter Uhr. Jeder Spieler rechnet seine eigene Partie.

use std::path::Path;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use rts_sim::rules::RuleFiles;
use rts_sim::{Command, Game, PlayerId, Rules, Scenario, Setup};

use crate::client::{Client, Incoming, Notice, forward};
use crate::host::{Host, MOST_BEHIND, PATIENCE, SILENCE};
use crate::link::Outlet;
use crate::protocol::{ClientId, Reason, ToGuest, ToHost, decode, encode};

const VERSION: u64 = 77;
const FRAME: Duration = Duration::from_millis(16);

fn data(name: &str) -> String {
    let data = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../game/data");
    std::fs::read_to_string(data.join(name)).unwrap()
}

pub fn rules() -> Arc<Rules> {
    static RULES: OnceLock<Arc<Rules>> = OnceLock::new();
    let load = || {
        let names = [
            "units",
            "weapons",
            "damage",
            "structures",
            "upgrades",
            "terrain",
            "ranks",
            "landmarks",
            "houses",
            "projects",
        ];
        let [
            units,
            weapons,
            damage,
            structures,
            upgrades,
            terrain,
            ranks,
            landmarks,
            houses,
            projects,
        ] = names.map(|name| data(&format!("{name}.ron")));
        let files = RuleFiles {
            units: &units,
            weapons: &weapons,
            damage: &damage,
            structures: &structures,
            upgrades: &upgrades,
            terrain: &terrain,
            ranks: &ranks,
            landmarks: &landmarks,
            houses: &houses,
            projects: &projects,
        };
        Arc::new(Rules::from_ron(&files).unwrap())
    };
    RULES.get_or_init(load).clone()
}

/// `people` Menschen, die ersten beiden im selben Team, gegen einen Computer
fn setup(people: usize) -> Setup {
    let mut scenario = Scenario::from_ron(&data("skirmish.ron")).unwrap();
    let players = people + 1;
    scenario.players = vec![scenario.players[0]; players];
    scenario.teams = (0..players).map(|p| u8::from(p < 2)).collect();
    scenario.starts = (0..players).collect();
    let mut computers = vec![None; people];
    computers.push(Some(rts_sim::Difficulty::Hard.into()));
    Setup {
        scenario,
        map: data("maps/oase.txt"),
        computers,
    }
}

struct Player {
    id: ClientId,
    client: Client,
    /// Was er verschickt und was bei ihm ankommt
    out: Receiver<Arc<Vec<u8>>>,
    into: Sender<Incoming>,
    game: Option<Game>,
    clock: f64,
    notices: Vec<Notice>,
    /// Rechnet er gerade?
    is_awake: bool,
}

struct Table {
    host: Host,
    now: Duration,
    players: Vec<Player>,
}

impl Table {
    fn new() -> Self {
        let mut table = Self {
            host: Host::new(VERSION, "Anna", [1, 2]),
            now: Duration::ZERO,
            players: Vec::new(),
        };
        table.sit(ClientId::HOST);
        table.deliver();
        table
    }

    fn sit(&mut self, id: ClientId) -> &mut Player {
        let (outlet, out) = Outlet::local();
        let (into, inbox) = channel();
        self.players.retain(|p| p.id != id);
        self.players.push(Player {
            id,
            client: Client::new(outlet, inbox),
            out,
            into,
            game: None,
            clock: 0.0,
            notices: Vec::new(),
            is_awake: true,
        });
        self.players.sort_by_key(|p| p.id);
        self.player(id)
    }

    fn player(&mut self, id: ClientId) -> &mut Player {
        self.players.iter_mut().find(|p| p.id == id).unwrap()
    }

    /// Jemand kommt herein. Liefert seine Kennung oder die Absage.
    fn enter(&mut self, name: &str, key: Option<[u64; 2]>) -> Result<ClientId, Reason> {
        self.enter_with(VERSION, name, key)
    }

    fn enter_with(
        &mut self,
        fingerprint: u64,
        name: &str,
        key: Option<[u64; 2]>,
    ) -> Result<ClientId, Reason> {
        let stranger = self.host.next_id();
        let name = name.into();
        let hello = ToHost::Hello {
            fingerprint,
            name,
            key,
        };
        if let Some(id) = self.host.greet(stranger, &hello) {
            self.sit(id);
            self.deliver();
            return Ok(id);
        }
        let refusal = self.host.take_outbox().pop().unwrap();
        assert!(refusal.is_last && refusal.to == stranger);
        match decode(&refusal.content) {
            Some(ToGuest::Refused(reason)) => Err(reason),
            other => panic!("{other:?}"),
        }
    }

    /// Bringt alle Nachrichten an ihr Ziel.
    fn deliver(&mut self) {
        for message in self.host.take_outbox() {
            if let Some(player) = self.players.iter().find(|p| p.id == message.to) {
                let (answers, _) = Outlet::local();
                forward(&message.content, &answers, &player.into);
                if let Some(ToGuest::Ping(number)) = decode(&message.content) {
                    self.host.hear(message.to, ToHost::Pong(number));
                }
            }
        }
        for player in &mut self.players {
            let notices = player.client.poll();
            for notice in &notices {
                let game = match notice {
                    Notice::Start(setup) => Game::new(rules(), (**setup).clone()),
                    Notice::Resume(content) => Game::load(rules(), content),
                    _ => continue,
                };
                player.game = Some(game.unwrap());
                player.clock = 0.0;
                player.client.loaded();
            }
            player.notices.extend(notices);
        }
    }

    /// Lässt so viele Sekunden vergehen.
    fn run(&mut self, seconds: u32) {
        let end = self.now + Duration::from_secs(seconds.into());
        while self.now < end {
            self.now += FRAME;
            for player in self.players.iter_mut().filter(|p| p.is_awake) {
                player.advance(FRAME);
            }
            for player in &self.players {
                while let Ok(content) = player.out.try_recv() {
                    self.host.hear(player.id, decode(&content).unwrap());
                }
            }
            self.host.advance(self.now);
            self.deliver();
        }
    }

    fn start(&mut self) {
        let people = self.players.len();
        let seats = self.players.iter().enumerate();
        let seats = seats.map(|(i, p)| (p.id, PlayerId(i as u8))).collect();
        let setup = setup(people);
        self.host
            .hear(ClientId::HOST, ToHost::Start { setup, seats });
        self.deliver();
    }

    /// Sind alle auf demselben Stand? Rechnet dazu jeden bis zum selben Tick.
    fn assert_same(&mut self) {
        let latest = self.players.iter().map(Player::tick).max().unwrap();
        for player in &mut self.players {
            while player.tick() < latest {
                let turn = player.client.next_turn(player.tick()).expect("Zug fehlt");
                player.game.as_mut().unwrap().play(turn);
            }
        }
        let hash = |p: &Player| p.game.as_ref().unwrap().world().state_hash();
        let hashes: Vec<u64> = self.players.iter().map(hash).collect();
        assert!(hashes.iter().all(|h| *h == hashes[0]), "{hashes:?}");
    }
}

impl Player {
    fn tick(&self) -> u32 {
        self.game.as_ref().map_or(0, |g| g.world().tick())
    }

    fn advance(&mut self, delta: Duration) {
        let Some(game) = &mut self.game else { return };
        self.clock = (self.clock + self.client.beat(delta.as_secs_f64())).min(5.0);
        while self.clock >= 1.0 {
            let Some(turn) = self.client.next_turn(game.world().tick()) else {
                self.clock = 1.0;
                break;
            };
            self.clock -= 1.0;
            game.play(turn);
            self.client
                .done(game.world().tick(), || game.world().state_hash());
        }
        if self.client.is_state_wanted() {
            let (tick, content) = (game.world().tick(), game.save().unwrap());
            self.client.send_state(tick, content);
        }
    }

    /// Schickt alle seine Einheiten irgendwohin.
    fn order(&self, x: i32, y: i32) {
        let game = self.game.as_ref().unwrap();
        let own = game.world().units().iter();
        let own = own.filter(|u| Some(u.owner) == self.client.player());
        self.client.order(Command::Move {
            units: own.map(|u| u.id).collect(),
            to: rts_sim::Vec2::from_metres(x, y),
            attack: true,
        });
    }

    fn chats(&self) -> Vec<&str> {
        let chats = self.notices.iter().filter_map(|n| match n {
            Notice::Chat { text, .. } => Some(text.as_str()),
            _ => None,
        });
        chats.collect()
    }
}

#[test]
fn guests_come_in_and_hear_what_they_missed() {
    let mut table = Table::new();
    let share = |content: &[u8]| ToHost::Share {
        topic: 1,
        content: content.to_vec(),
    };
    table.host.hear(ClientId::HOST, share(b"Oase"));
    let bernd = table.enter("Bernd\n\u{202E}", None).unwrap();
    let other = table.enter("Bernd", None).unwrap();
    let names = |t: &mut Table| {
        let people = t.player(bernd).client.people().iter();
        people.map(|p| p.name.clone()).collect::<Vec<_>>()
    };
    assert_eq!(names(&mut table), ["Anna", "Bernd", "Bernd 2"]);
    let knows = |t: &mut Table, id: ClientId, wanted: &[u8]| {
        let notices = t.player(id).notices.iter();
        let mut shared = notices
            .filter(|n| matches!(n, Notice::Shared { topic: 1, content } if content == wanted));
        shared.next().is_some()
    };
    assert!(knows(&mut table, other, b"Oase"));

    // Gäste haben nichts zu bestimmen, nur zu wünschen.
    table.host.hear(bernd, share(b"Eisfjord"));
    table.host.hear(bernd, ToHost::Remove(other));
    table.host.hear(
        bernd,
        ToHost::Start {
            setup: setup(1),
            seats: vec![(bernd, PlayerId(0))],
        },
    );
    table.host.hear(bernd, ToHost::Wish(b"Rot".to_vec()));
    table.deliver();
    assert!(!knows(&mut table, other, b"Eisfjord") && !table.host.is_playing());
    let wishes = table.player(ClientId::HOST).notices.iter();
    let wishes = wishes.filter(
        |n| matches!(n, Notice::Wish { from, content } if *from == bernd && content == b"Rot"),
    );
    assert_eq!(wishes.count(), 1);

    table.host.hear(ClientId::HOST, ToHost::Remove(other));
    table.deliver();
    assert_eq!(names(&mut table), ["Anna", "Bernd"]);
    let last = table.player(other).notices.last();
    assert!(matches!(last, Some(Notice::Ended(Reason::Removed))));

    assert_eq!(
        table.enter_with(VERSION + 1, "Carla", None),
        Err(Reason::OtherVersion)
    );
    for number in 0..6 {
        table.enter(&format!("Gast {number}"), None).unwrap();
    }
    assert_eq!(table.enter("Zu spät", None), Err(Reason::Full));
}

#[test]
fn everybody_computes_the_same_match() {
    let mut table = Table::new();
    let guests = ["Bernd", "Carla"].map(|name| table.enter(name, None).unwrap());
    table.start();
    assert_eq!(table.enter("Zu spät", None), Err(Reason::Running));
    for round in 0..12 {
        for (i, id) in [ClientId::HOST, guests[0], guests[1]]
            .into_iter()
            .enumerate()
        {
            table
                .player(id)
                .order(100 + 30 * i as i32 + 7 * round, 200 - 5 * round);
        }
        table.run(3);
    }
    let ticks: Vec<u32> = table.players.iter().map(Player::tick).collect();
    assert!(ticks.iter().all(|t| (1060..=1085).contains(t)), "{ticks:?}");
    table.assert_same();
    // Niemand gibt Befehle für einen anderen, und jeder Befehl kam an.
    let world = table.players[0].game.as_ref().unwrap().world();
    assert!(world.units().iter().any(|u| u.owner == PlayerId(2)));
}

#[test]
fn a_pause_holds_everyone_and_tempo_speeds_up() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    table.start();
    table.run(4);
    table.player(bernd).client.send(&ToHost::Pause(true));
    table.run(1);
    let before = table.players[0].tick();
    table.players[0].order(120, 120);
    table.run(5);
    assert_eq!(table.players[0].tick(), before);
    assert_eq!(table.players[0].client.standing().paused_by, Some(bernd));
    // Weiter geht es, sobald jemand das will.
    table.players[0].client.send(&ToHost::Pause(false));
    table.player(bernd).client.send(&ToHost::Tempo(50));
    table.players[0].client.send(&ToHost::Tempo(200));
    table.run(5);
    let passed = table.players[0].tick() - before;
    assert!(
        (285..=305).contains(&passed),
        "{passed} Ticks in fünf Sekunden"
    );
    table.assert_same();
}

#[test]
fn a_lost_player_is_awaited_then_replaced_and_may_return() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    let carla = table.enter("Carla", None).unwrap();
    table.start();
    table.run(10);
    let key = table.player(bernd).client.key();
    table.players.retain(|p| p.id != bernd);
    table.host.lose(bernd);
    table.run(5);
    let before = table.players[0].tick();
    let standing = table.players[0].client.standing().clone();
    assert!(
        matches!(standing.missing[..], [(id, 50..=57)] if id == bernd),
        "{standing:?}"
    );
    table.run(5);
    assert_eq!(table.players[0].tick(), before, "sie warten");

    // Rechtzeitig zurück: weiter geht es, ohne dass der Computer etwas getan hat.
    assert_eq!(table.enter("Egal", key), Ok(bernd));
    table.run(5);
    assert!(table.player(bernd).tick() > before + 100);
    assert_eq!(table.player(bernd).client.player(), Some(PlayerId(1)));
    let level = |t: &Table, p| t.players[0].game.as_ref().unwrap().level(PlayerId(p));
    assert_eq!(level(&table, 1), None);
    table.assert_same();

    // Diesmal bleibt er zu lange weg. Der Computer übernimmt und gibt den Platz später zurück.
    table.host.lose(bernd);
    table.players.retain(|p| p.id != bernd);
    table.run(PATIENCE.as_secs() as u32 + 15);
    assert!(level(&table, 1).is_some());
    let moved_on = table.players[0].tick();
    assert_eq!(table.enter("Egal", key), Ok(bernd));
    table.run(10);
    assert!(
        table.players[0].tick() > moved_on + 250,
        "für ihn hält niemand mehr an"
    );
    assert_eq!(level(&table, 1), None);
    assert!(table.players[0].client.standing().is_running());
    let standing = table.players[0].client.standing().clone();
    assert_eq!(table.player(bernd).client.standing(), &standing);
    let behind = table.players[0].tick() - table.player(bernd).tick();
    assert!(behind < 15, "er holt auf, zurück liegt er {behind}");
    table.player(bernd).order(150, 150);
    table.run(3);
    table.assert_same();

    // Wer absichtlich geht, wird sofort vertreten und kommt nicht wieder.
    let key = table.player(carla).client.key();
    table.host.hear(carla, ToHost::Leave);
    table.players.retain(|p| p.id != carla);
    table.run(2);
    assert!(level(&table, 2).is_some());
    assert_eq!(table.enter("Carla", key), Err(Reason::Running));
    table.assert_same();
}

#[test]
fn whoever_deviates_is_put_right() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    table.start();
    table.run(5);
    // Bei ihm geschieht etwas, wovon niemand sonst weiß.
    let ghost = table.player(bernd);
    let units: Vec<_> = ghost
        .game
        .as_ref()
        .unwrap()
        .world()
        .units()
        .iter()
        .map(|u| u.id)
        .collect();
    let to = rts_sim::Vec2::from_metres(150, 150);
    let (player, attack) = (PlayerId(1), false);
    let command = Command::Move { units, to, attack };
    let turn = rts_sim::Turn {
        commands: vec![rts_sim::PlayerCommand { player, command }],
        changes: Vec::new(),
    };
    ghost.client.next_turn(ghost.tick());
    ghost.game.as_mut().unwrap().play(turn);
    table.run(10);
    let resumed = table.player(bernd).notices.iter();
    assert_eq!(
        resumed.filter(|n| matches!(n, Notice::Resume(_))).count(),
        1
    );
    table.assert_same();
}

#[test]
fn the_others_wait_for_a_slow_computer() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    table.start();
    table.run(3);
    table.player(bernd).is_awake = false;
    let before = table.player(bernd).tick();
    table.run(8);
    assert!(table.players[0].tick() <= before + MOST_BEHIND + 3);
    assert_eq!(table.players[0].client.standing().slow, Some(bernd));
    table.player(bernd).is_awake = true;
    table.run(6);
    assert_eq!(table.players[0].client.standing().slow, None);
    assert!(table.players[0].tick() > before + 150);
    table.assert_same();

    // Der Gastgeber muss nicht ewig warten.
    table.player(bernd).is_awake = false;
    table.run(5);
    table.players[0].client.send(&ToHost::Replace(bernd));
    let before = table.players[0].tick();
    table.run(5);
    assert!(table.players[0].tick() > before + 100);
}

#[test]
fn whoever_falls_silent_is_gone() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    table.players.retain(|p| p.id != bernd);
    table.run(SILENCE.as_secs() as u32 + 3);
    assert_eq!(table.players[0].client.people().len(), 1);
}

#[test]
fn chat_reaches_whom_it_should() {
    let mut table = Table::new();
    let ally = table.enter("Bernd", None).unwrap();
    let foe = table.enter("Carla", None).unwrap();
    let say = |allies, text: &str| ToHost::Chat {
        allies,
        text: text.into(),
    };
    table.host.hear(ally, say(true, "Hallo\u{7}!"));
    table.deliver();
    assert_eq!(
        table.player(foe).chats(),
        ["Hallo!"],
        "vor der Partie hört es jeder"
    );
    table.start();
    table.run(1);
    table.host.hear(ally, say(true, "Nur für uns"));
    table.host.hear(ally, say(false, "Für alle"));
    table.host.hear(ally, say(false, "  "));
    table
        .host
        .hear(ally, ToHost::Mark(rts_sim::Vec2::from_metres(80, 90)));
    table.deliver();
    assert_eq!(
        table.player(ClientId::HOST).chats(),
        ["Hallo!", "Nur für uns", "Für alle"]
    );
    assert_eq!(table.player(foe).chats(), ["Hallo!", "Für alle"]);
    let marks = |t: &mut Table, id| {
        let notices = t.player(id).notices.iter();
        notices.filter(|n| matches!(n, Notice::Mark { .. })).count()
    };
    assert_eq!(
        (marks(&mut table, ClientId::HOST), marks(&mut table, foe)),
        (1, 0)
    );
    for _ in 0..100 {
        table.host.hear(foe, say(false, "Spam"));
    }
    table.deliver();
    assert!(table.player(ally).chats().len() < 20);
}

#[test]
fn a_round_can_play_again_and_ends_with_its_host() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    let carla = table.enter("Carla", None).unwrap();
    table.start();
    table.run(3);
    table.host.lose(carla);
    table.players.retain(|p| p.id != carla);
    table.host.hear(ClientId::HOST, ToHost::Reopen);
    table.deliver();
    assert!(!table.host.is_playing());
    assert_eq!(table.player(bernd).client.people().len(), 2);
    let dora = table.enter("Dora", None).unwrap();
    table.start();
    table.run(4);
    assert!(table.player(dora).tick() > 90);
    table.assert_same();

    table.host.hear(ClientId::HOST, ToHost::Leave);
    table.deliver();
    assert!(table.host.is_closed());
    let last = table.player(bernd).notices.last();
    assert!(matches!(last, Some(Notice::Ended(Reason::Closed))));
}

/// Was auch immer ein Fremder schickt, der Gastgeber bleibt ruhig.
#[test]
fn garbage_is_ignored() {
    let mut table = Table::new();
    let bernd = table.enter("Bernd", None).unwrap();
    table.start();
    table.run(1);
    let mut rng = rts_sim::rng::Rng::new(5);
    let sample = encode(&ToHost::Order(Command::Stop {
        units: vec![rts_sim::EntityId(3)],
    }));
    for round in 0..20_000 {
        let mut bytes: Vec<u8> = if round % 2 == 0 {
            sample.clone()
        } else {
            (0..rng.below(40)).map(|_| rng.below(256) as u8).collect()
        };
        for _ in 0..rng.below(4) {
            let length = bytes.len() as u32;
            if length > 0 {
                bytes[rng.below(length) as usize] = rng.below(256) as u8;
            }
        }
        // Gehen und Schließen sind erlaubt, würden hier aber nur stören.
        if let Some(message) =
            decode::<ToHost>(&bytes).filter(|m| !matches!(m, ToHost::Leave | ToHost::Pause(_)))
        {
            table.host.hear(bernd, message);
        }
    }
    table.run(5);
    assert!(table.players[0].tick() > 100);
}
