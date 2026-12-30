// SPDX-License-Identifier: GPL-3.0-or-later
//! Dieselbe Runde über echte Verbindungen auf diesem Rechner: direkt, über den Vermittlungsserver und mit Suche.

use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::thread;
use std::time::{Duration, Instant};

use rts_net::beacon::Finder;
use rts_net::protocol::ToHost;
use rts_net::relay::Room;
use rts_net::{Client, Entrance, Notice, Reason, Server, Target};
use rts_sim::{Command, PlayerId, Setup, Turn};

const VERSION: u64 = 4711;

/// Wartet auf etwas, aber nicht ewig.
fn wait<T>(what: &str, mut look: impl FnMut() -> Option<T>) -> T {
    let start = Instant::now();
    loop {
        if let Some(found) = look() {
            return found;
        }
        assert!(start.elapsed() < Duration::from_secs(20), "{what}");
        thread::sleep(Duration::from_millis(5));
    }
}

fn wait_for(client: &mut Client, what: &str, is_it: impl Fn(&Notice) -> bool) -> Notice {
    wait(what, || client.poll().into_iter().find(|n| is_it(n)))
}

fn setup() -> Setup {
    let scenario = "(seed: 1, players: [usa, china], supplies: 5000, points: 0, base: \"headquarters\", starting_units: [])";
    let folder = std::path::Path::new(env!("CARGO_MANIFEST_DIR"));
    let text = std::fs::read_to_string(folder.join("../../game/data/skirmish.ron"));
    let text = text.unwrap_or(scenario.into());
    Setup {
        scenario: rts_sim::Scenario::from_ron(&text).unwrap(),
        map: "egal".into(),
        computers: vec![None, None],
    }
}

/// Beide bekommen dieselben Züge, und jeder Befehl kommt genau einmal vor.
fn play(host: &mut Client, guest: &mut Client) {
    let seats = vec![(host.me(), PlayerId(0)), (guest.me(), PlayerId(1))];
    host.send(&ToHost::Start {
        setup: setup(),
        seats,
    });
    for client in [&mut *host, &mut *guest] {
        wait_for(client, "Beginn", |n| matches!(n, Notice::Start(_)));
        client.loaded();
    }
    assert_eq!(guest.player(), Some(PlayerId(1)));
    let mut logs: [Vec<Turn>; 2] = Default::default();
    let start = Instant::now();
    while logs.iter().any(|log| log.len() < 60) {
        assert!(start.elapsed() < Duration::from_secs(20), "Züge fehlen");
        for (client, log) in [&mut *host, &mut *guest].into_iter().zip(&mut logs) {
            client.poll();
            while let Some(turn) = client.next_turn(log.len() as u32) {
                log.push(turn);
                client.done(log.len() as u32, || 9);
                if log.len() % 10 == 5 {
                    client.order(Command::Research { upgrade: log.len() });
                }
            }
        }
        thread::sleep(Duration::from_millis(3));
    }
    let [ours, theirs] = logs.map(|log| log[..60].to_vec());
    assert_eq!(ours, theirs);
    let commands: Vec<_> = ours.iter().flat_map(|t| &t.commands).collect();
    for player in [PlayerId(0), PlayerId(1)] {
        let own = commands.iter().filter(|c| c.player == player);
        assert!(own.count() >= 5, "{commands:?}");
    }
}

fn open(relay: Option<String>) -> (Server, Client) {
    let entrance = Entrance { relay, port: None };
    let (server, mut host) = Server::open(VERSION, "Anna", &entrance).unwrap();
    wait_for(&mut host, "Willkommen", |n| matches!(n, Notice::Welcome));
    (server, host)
}

fn knock(target: Target, version: u64) -> Client {
    Client::connect(target, version, "Bernd", None)
}

fn refusal(client: &mut Client) -> Reason {
    match wait_for(client, "Absage", |n| matches!(n, Notice::Ended(_))) {
        Notice::Ended(reason) => reason,
        _ => unreachable!(),
    }
}

#[test]
fn a_guest_joins_over_the_network() {
    let (server, mut host) = open(None);
    let address = || Target::Direct(format!("127.0.0.1:{}", server.port()));
    assert_eq!(refusal(&mut knock(address(), 1)), Reason::OtherVersion);
    let nobody = Target::Direct("127.0.0.1:9".into());
    assert_eq!(refusal(&mut knock(nobody, VERSION)), Reason::Unreachable);

    // Wer etwas ganz anderes schickt, wird getrennt.
    let mut odd = TcpStream::connect(("127.0.0.1", server.port())).unwrap();
    std::io::Write::write_all(&mut odd, b"GET / HTTP/1.1\r\n\r\n").unwrap();
    odd.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
    let mut answer = Vec::new();
    let _ = std::io::Read::read_to_end(&mut odd, &mut answer);
    assert!(answer.len() < 50);

    let mut guest = knock(address(), VERSION);
    wait_for(&mut guest, "Willkommen", |n| matches!(n, Notice::Welcome));
    play(&mut host, &mut guest);

    // Die Verbindung reißt ab, und er kommt mit seinem Ausweis zurück.
    let key = guest.key();
    drop(guest);
    wait("Er fehlt", || {
        host.poll();
        (!host.standing().missing.is_empty()).then_some(())
    });
    let mut guest = Client::connect(address(), VERSION, "Bernd", key);
    wait("Der Gastgeber soll den Stand schicken", || {
        host.poll();
        host.is_state_wanted().then_some(())
    });
    host.send_state(60, vec![7; 3_000_000]);
    let stand = wait_for(&mut guest, "Stand", |n| matches!(n, Notice::Resume(_)));
    assert!(matches!(stand, Notice::Resume(bytes) if bytes.len() == 3_000_000));
    guest.loaded();
    wait("Es geht weiter", || {
        host.poll();
        host.standing().is_running().then_some(())
    });

    drop(server);
    assert_eq!(refusal(&mut guest), Reason::Closed);
}

#[test]
fn a_guest_joins_through_the_relay() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let relay = listener.local_addr().unwrap().to_string();
    thread::spawn(move || rts_relay::serve(&listener));

    let (server, mut host) = open(Some(relay.clone()));
    let code = wait("Raumcode", || match server.room() {
        Room::Open(code) => Some(code),
        _ => None,
    });
    assert_eq!(code.len(), rts_relay::CODE_LENGTH);
    let room = |code: &str| {
        let (relay, code) = (relay.clone(), code.into());
        Target::Room { relay, code }
    };
    assert_eq!(
        refusal(&mut knock(room("ABCDEF"), VERSION)),
        Reason::NoSuchRoom
    );
    // Kleinbuchstaben und Leerzeichen stören nicht.
    let spoken = format!(" {} {} ", &code[..3].to_lowercase(), &code[3..]);
    let mut guest = knock(room(&spoken), VERSION);
    wait_for(&mut guest, "Willkommen", |n| matches!(n, Notice::Welcome));
    play(&mut host, &mut guest);

    drop(server);
    assert_eq!(refusal(&mut guest), Reason::Closed);
    wait("Der Raum ist zu", || {
        let mut late = knock(room(&code), VERSION);
        (refusal(&mut late) == Reason::NoSuchRoom).then_some(())
    });
}

#[test]
fn an_absent_relay_is_reported() {
    let (server, _host) = open(Some("127.0.0.1:9".into()));
    wait("Meldung", || {
        (server.room() == Room::Unreachable).then_some(())
    });
    let target = Target::Room {
        relay: "127.0.0.1:9".into(),
        code: "ABCDEF".into(),
    };
    assert_eq!(refusal(&mut knock(target, VERSION)), Reason::NoRelay);
}

#[test]
fn a_match_is_found_in_the_local_network() {
    let (server, _host) = open(None);
    server.announce("Oase", 4);
    let mut finder = Finder::new(&[Ipv4Addr::LOCALHOST]).unwrap();
    let found = wait("Partie finden", || {
        let mut found = finder.poll().into_iter();
        // Der erste Ruf kann noch ohne die Karte beantwortet sein.
        found.find(|f| f.address.port() == server.port() && !f.banner.map.is_empty())
    });
    let banner = found.banner;
    assert_eq!(
        (banner.host.as_str(), banner.map.as_str()),
        ("Anna", "Oase")
    );
    assert_eq!(
        (banner.people, banner.places, banner.is_playing),
        (1, 4, false)
    );
    assert_eq!(banner.fingerprint, VERSION);
    drop(server);
    wait("Danach verschwindet sie", || {
        finder.poll().is_empty().then_some(())
    });
}
