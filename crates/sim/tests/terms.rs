// SPDX-License-Identifier: GPL-3.0-or-later
//! Abmachungen für eine Partie: Frieden, Zeitlimit, Siegbedingung, aufgedeckte Karte und Schläge.

mod common;

use common::{
    by, field_in, is_complete, knows, metres, run_until, structure_kind, units_of, world_with,
};
use rts_sim::rules::Role;
use rts_sim::world::{Barrier, Disclosure, Goal, Hold};
use rts_sim::{Command, Computer, Difficulty, Event, Focus, PlayerId, World};

const TANK: Role = Role::MainBattleTank;

fn has_fired(world: &World) -> bool {
    let mut events = world.events().iter();
    events.any(|e| matches!(e, Event::Fired { .. }))
}

fn base_of(world: &World, player: u8) -> rts_sim::EntityId {
    let kind = structure_kind(world, "headquarters");
    let mut own = world.structures().iter();
    let is_base = |s: &&rts_sim::world::Structure| s.owner == PlayerId(player) && s.kind == kind;
    own.find(is_base).unwrap().id
}

#[test]
fn nobody_shoots_during_the_truce() {
    let (mut world, tanks) = field_in(&[(TANK, 60, 60)], |_| {}, |s| s.terms.truce = 120);
    let foe = units_of(&world, 1)[0];
    let (units, target) = (vec![foe], tanks[0]);
    let (to, attack) = (metres(80, 60), true);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    while world.is_truce() {
        let units = vec![foe];
        world.step(&[by(1, Command::Attack { units, target })]);
        assert!(!has_fired(&world), "Schuss bei Tick {}", world.tick());
    }
    assert!(knows(&world, 0, foe), "sie stehen sich schon gegenüber");
    run_until(&mut world, 90, has_fired);
}

#[test]
fn computers_keep_the_truce_and_attack_afterwards() {
    let mut world = world_with(|s| s.terms.truce = 480);
    let computer = |p| Computer::new(PlayerId(p), Difficulty::Hard, Focus::Armour);
    let mut computers = [computer(0), computer(1)];
    let mut first_shot = None;
    while first_shot.is_none() && world.tick() < 30 * 60 * 20 {
        let commands = computers.iter_mut().flat_map(|c| c.commands(&world));
        let commands: Vec<_> = commands.collect();
        world.step(&commands);
        first_shot = has_fired(&world).then_some(world.tick());
    }
    let first_shot = first_shot.expect("nach dem Frieden wird gekämpft");
    assert!(first_shot > 480 * 30, "Schuss bei Tick {first_shot}");
}

#[test]
fn when_time_is_up_the_better_fighter_wins() {
    let (mut world, tanks) = field_in(&[(TANK, 60, 60)], |_| {}, |s| s.terms.limit = 300);
    assert_eq!(world.winner(), None);
    let victim = units_of(&world, 1)[0];
    common::find_and_attack(&mut world, 0, tanks, victim);
    run_until(&mut world, 3600, |w| {
        w.unit(victim).is_none() || w.unit(units_of(w, 0)[0]).is_none()
    });
    let winner = u8::from(world.unit(victim).is_some());
    let (destroyed, _) = world.score(PlayerId(winner));
    assert!(destroyed > 0 && world.score(PlayerId(1 - winner)).0 == 0);
    assert_eq!(world.winner(), None, "noch ist Zeit");
    run_until(&mut world, 9000, |w| w.time_left() == Some(0));
    assert_eq!(world.winner(), Some(PlayerId(winner)));
}

#[test]
fn losing_the_last_command_centre_ends_the_game() {
    let mut world = world_with(|s| s.terms.goal = Goal::Headquarters);
    assert_eq!(world.winner(), None);
    let structure = base_of(&world, 1);
    assert!(is_complete(&world, structure));
    world.step(&[by(1, Command::Sell { structure })]);
    assert_eq!(world.winner(), Some(PlayerId(0)));
    assert!(units_of(&world, 1).is_empty(), "auch die Truppen sind fort");
    let record = &world.player(PlayerId(0)).unwrap().record;
    assert_eq!(record.units_destroyed, 0, "dafür gibt es keine Punkte");

    // Sonst kämpfen die Truppen weiter.
    let mut world = world_with(|_| {});
    let structure = base_of(&world, 1);
    world.step(&[by(1, Command::Sell { structure })]);
    assert_eq!(world.winner(), None);
}

#[test]
fn map_can_be_known_from_the_start() {
    let known = |disclosure| {
        let world = world_with(|s| s.terms.disclosure = disclosure);
        let view = world.view(PlayerId(0)).unwrap();
        let depots = view.depots().len();
        (depots, knows(&world, 0, base_of(&world, 1)))
    };
    let all = known(Disclosure::Everything);
    let terrain = known(Disclosure::Terrain);
    let nothing = known(Disclosure::Nothing);
    assert!(nothing.0 < terrain.0 && terrain.0 == all.0);
    assert!(!nothing.1 && !terrain.1 && all.1);
}

#[test]
fn strikes_can_be_banned() {
    let world = |no_strikes| {
        world_with(|s| {
            s.terms.no_strikes = no_strikes;
            s.points = 5000;
        })
    };
    let (usual, mut calm) = (world(false), world(true));
    let player = PlayerId(0);
    let upgrades = 0..usual.rules().upgrades.len();
    let banned: Vec<usize> = upgrades
        .clone()
        .filter(|u| calm.barrier(player, *u) == Err(Barrier::Banned))
        .collect();
    assert!(!banned.is_empty());
    let is_open = |w: &World, u| !matches!(w.barrier(player, u), Err(Barrier::Banned));
    assert!(upgrades.clone().all(|u| is_open(&usual, u)));
    // Was sonst auf einen Schlag folgt, geht auch ohne ihn. Alles andere wird erforscht.
    for upgrade in upgrades {
        calm.step(&[by(0, Command::Research { upgrade })]);
    }
    let state = calm.player(player).unwrap();
    assert!(state.strikes.is_empty());
    assert!(banned.iter().all(|u| !state.has(*u)));
    let weapon = calm.rules().weapons.len() - 1;
    let check = calm.check_strike(player, weapon, metres(60, 60));
    assert_eq!(check, Err(Hold::Unavailable));
}
