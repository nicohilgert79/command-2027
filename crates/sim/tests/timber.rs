// SPDX-License-Identifier: GPL-3.0-or-later
//! Rodung: Wer im Wald baut, fällt erst die Bäume, und der Computer nur, wenn er sonst keinen Platz findet.

mod common;

use std::sync::Arc;

use common::{by, place, run_until, scenario, structure_kind, units_of, with_role};
use rts_sim::map::{Area, Facing, Terrain};
use rts_sim::rules::{Faction, Role};
use rts_sim::world::{FELLING, Order, Refusal};
use rts_sim::{Command, Difficulty, EntityId, Map, Opponent, PlayerId, Vec2, World};

const MINUTE: u32 = 60 * rts_sim::TICKS_PER_SECOND;
const ME: PlayerId = PlayerId(0);

fn metres(x: i32, y: i32) -> Vec2 {
    Vec2::from_metres(x, y)
}

/// Zwei Startplätze links und rechts, dazwischen die Zeichen aus `change`.
fn land(change: impl Fn(i32, i32) -> char) -> World {
    let rows = (0..60).map(|y| {
        let row = (0..100).map(|x| match (x, y) {
            (12, 30) => '1',
            (87, 30) => '2',
            (12, 44) | (87, 16) => '$',
            _ => change(x, y),
        });
        row.collect::<String>()
    });
    let map = Map::from_text(&rows.collect::<Vec<_>>().join("\n")).unwrap();
    let mut setup = scenario();
    setup.players = vec![Faction::Usa, Faction::Russia];
    setup.supplies = 20_000;
    World::new(Arc::new(common::rules()), map, &setup).unwrap()
}

/// Ein Waldstück rechts neben der Basis des ersten Spielers
fn beside_a_forest() -> World {
    land(|x, y| {
        if (20..32).contains(&x) && (20..40).contains(&y) {
            'f'
        } else {
            '.'
        }
    })
}

fn draw(world: &mut World, kind: &str, from: Vec2, to: Vec2) {
    let kind = structure_kind(world, kind);
    let units = with_role(world, 0, Role::Engineer);
    let line = Command::Fortify {
        units,
        kind,
        from,
        to,
    };
    world.step(&[by(0, line)]);
}

fn trees_at(world: &World, at: Vec2) -> bool {
    world.map().terrain_at(at) == Terrain::Forest
}

/// Ticks vom ersten Handgriff an einer Baustelle bis zum fertigen Gebäude
fn time_to_build(world: &mut World, site: EntityId) -> u32 {
    let is_begun = |w: &World| {
        let engineers = w.units().iter().filter(|u| u.owner == ME);
        engineers
            .filter(|u| matches!(u.order, Order::Work { .. }))
            .any(|u| w.toils_at(u).is_some())
    };
    run_until(world, MINUTE, is_begun);
    let begin = world.tick();
    run_until(world, 3 * MINUTE, |w| {
        w.structure(site).unwrap().is_complete(w.rules())
    });
    world.tick() - begin
}

#[test]
fn engineers_fell_the_trees_before_they_build() {
    let mut world = beside_a_forest();
    let open = place(&mut world, "power_plant", metres(80, 60));
    let in_the_open = time_to_build(&mut world, open);

    let mut world = beside_a_forest();
    let site = place(&mut world, "power_plant", metres(100, 120));
    let area = world.structure(site).unwrap().area;
    let trees = world.trees_in(area);
    assert_eq!(world.structure(site).unwrap().trees, trees);
    assert!(trees >= 20, "nur {trees} Waldfelder");

    // Solange Bäume stehen, wächst nichts.
    run_until(&mut world, MINUTE, |w| {
        w.structure(site).unwrap().trees < trees
    });
    let state = world.structure(site).unwrap();
    assert_eq!((state.trees, state.built), (trees - 1, 0));
    run_until(&mut world, MINUTE, |w| {
        w.structure(site).unwrap().trees == 0
    });
    assert!(area.nearest_point(metres(0, 0)).x > 0 && world.trees_in(area) == 0);

    let mut world = beside_a_forest();
    let site = place(&mut world, "power_plant", metres(100, 120));
    let in_the_woods = time_to_build(&mut world, site);
    let felling = in_the_woods - in_the_open;
    assert!(
        felling.abs_diff(trees * FELLING) < 45,
        "{felling} Ticks für {trees} Waldfelder"
    );
}

#[test]
fn a_swathe_stays_open_and_offers_no_cover() {
    let mut world = beside_a_forest();
    let supplies = world.player(ME).unwrap().supplies;
    let kind = structure_kind(&world, "clearing");
    let (from, to) = (metres(74, 120), metres(134, 120));
    let plan = world.plan_line(ME, kind, from, to).unwrap();
    assert_eq!(
        (plan.cost, plan.trees),
        (0, 36),
        "zwölf Zellen lang, drei breit"
    );
    assert_eq!(
        world
            .plan_line(ME, kind, metres(20, 40), metres(60, 40))
            .unwrap()
            .problem(),
        Some(Refusal::NoForest)
    );

    draw(&mut world, "clearing", from, to);
    assert!(world.structures().iter().any(|s| s.kind == kind));
    run_until(&mut world, 2 * MINUTE, |w| {
        w.structures().iter().all(|s| s.kind != kind)
    });
    for x in [82, 100, 126] {
        for y in [116, 120, 124] {
            assert!(!trees_at(&world, metres(x, y + 2)), "Baum bei {x}|{y}");
        }
        assert!(trees_at(&world, metres(x, 110)), "daneben bleibt der Wald");
    }
    assert_eq!(world.player(ME).unwrap().supplies, supplies);
    // Dann ruht der Pionier.
    world.step(&[]);
    let engineer = with_role(&world, 0, Role::Engineer)[0];
    assert!(matches!(world.unit(engineer).unwrap().order, Order::Idle));
}

#[test]
fn trenches_run_through_a_forest() {
    let mut world = beside_a_forest();
    draw(&mut world, "trench", metres(90, 100), metres(90, 124));
    let kind = structure_kind(&world, "trench");
    assert!(
        world
            .structures()
            .iter()
            .any(|s| s.kind == kind && s.trees > 0)
    );
    run_until(&mut world, 2 * MINUTE, |w| {
        let trenches = w.structures().iter().filter(|s| s.kind == kind);
        trenches.clone().count() > 0 && trenches.clone().all(|s| s.is_complete(w.rules()))
    });
    assert!(world.map().has_trench(metres(90, 110)) && !trees_at(&world, metres(90, 110)));
}

/// Was der Gegner rodet, erfährt man erst, wenn man es sieht.
#[test]
fn clearings_stay_unknown_until_seen() {
    let mut world = beside_a_forest();
    draw(&mut world, "clearing", metres(90, 120), metres(110, 120));
    run_until(&mut world, MINUTE, |w| !w.clearings(None).is_empty());
    let felled = world.clearings(None).len();
    assert_eq!(world.clearings(Some(ME)).len(), felled);
    assert!(world.clearings(Some(PlayerId(1))).is_empty());

    let scouts: Vec<EntityId> = units_of(&world, 1);
    let go = Command::Move {
        units: scouts,
        to: metres(136, 120),
        attack: false,
    };
    world.step(&[by(1, go)]);
    run_until(&mut world, 3 * MINUTE, |w| {
        !w.clearings(Some(PlayerId(1))).is_empty()
    });
}

/// Auf freiem Feld rodet der Computer nichts, mitten im Wald bleibt ihm nichts anderes übrig.
#[test]
fn the_computer_only_clears_when_there_is_no_other_place() {
    let clears = |mut world: World| {
        let mut computer = Opponent::from(Difficulty::Hard).join(&mut world, ME, 7);
        for _ in 0..3 * MINUTE {
            let commands: Vec<_> = computer.commands(&world).into_iter().collect();
            world.step(&commands);
        }
        let own = world.structures().iter().filter(|s| s.owner == ME);
        (world.clearings(None).len(), own.count())
    };
    let above_the_base = land(|x, y| if x < 60 && y < 20 { 'f' } else { '.' });
    let (felled, built) = clears(above_the_base);
    assert!(
        felled <= 6,
        "{felled} Waldfelder für einen Graben am Waldrand"
    );
    assert!(built > 2);

    let in_the_woods = land(|x, y| {
        let from_base = (x - 12).abs().max((y - 30).abs());
        let from_depot = (x - 12).abs().max((y - 44).abs());
        if (5..30).contains(&from_base) && from_depot > 3 {
            'f'
        } else {
            '.'
        }
    });
    let (felled, built) = clears(in_the_woods);
    assert!(
        felled > 20 && built > 2,
        "{felled} Waldfelder, {built} Gebäude"
    );
}

#[test]
fn two_sites_share_the_same_trees() {
    let mut world = beside_a_forest();
    draw(&mut world, "clearing", metres(90, 120), metres(110, 120));
    let kind = structure_kind(&world, "power_plant");
    let at = metres(100, 120);
    let area = world.placement(ME, kind, at, Facing::South).unwrap();
    assert!(area.overlaps(Area::around(at, (1, 1))));
    let plant = place(&mut world, "power_plant", at);
    run_until(&mut world, 3 * MINUTE, |w| {
        w.structure(plant).unwrap().is_complete(w.rules())
    });
    assert_eq!(world.trees_in(area), 0);
}

/// Wer seine Pioniere abzieht, lässt den Rest des Waldes stehen, und nichts bleibt liegen.
#[test]
fn an_abandoned_swathe_is_forgotten() {
    let mut world = beside_a_forest();
    draw(&mut world, "clearing", metres(90, 120), metres(110, 120));
    run_until(&mut world, MINUTE, |w| !w.clearings(None).is_empty());
    let stop = Command::Stop {
        units: with_role(&world, 0, Role::Engineer),
    };
    world.step(&[by(0, stop)]);
    let felled = world.clearings(None).len();
    for _ in 0..MINUTE / 4 {
        world.step(&[]);
    }
    let kind = structure_kind(&world, "clearing");
    assert!(world.structures().iter().all(|s| s.kind != kind));
    assert_eq!(world.clearings(None).len(), felled);
}
