// SPDX-License-Identifier: GPL-3.0-or-later
//! Fördertürme, Pipelines und Versorgungsflüge mit den ausgelieferten Spieldaten.

mod common;

use common::{build, by, is_complete, near_base, place, run_until, set_count, structure_kind};
use common::{units_of, with_role, world_with};
use rts_sim::map::{Area, Facing};
use rts_sim::rules::{Faction, Role};
use rts_sim::world::{FIELD_SIZE, PipelineProblem, Refusal};
use rts_sim::{Command, EntityId, Event, Fx, PlayerId, TICKS_PER_SECOND, Vec2, World};

const ME: PlayerId = PlayerId(0);
const MINUTE: u32 = 60 * TICKS_PER_SECOND;

/// Ein Spieler allein mit reichlich Nachschub und einem Pionier.
fn peaceful() -> World {
    world_with(|s| {
        s.players.truncate(1);
        s.supplies = 50_000;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    })
}

/// Das Ölfeld gleich neben der Basis.
fn field(world: &World) -> Vec2 {
    let start = world.map().starts()[0];
    let fields = world.map().oil_fields().iter().copied();
    fields.min_by_key(|f| (*f - start).length()).unwrap()
}

/// Nachschubzentrum und Förderturm, aber noch keine Pipeline.
fn with_well(world: &mut World) -> (EntityId, EntityId) {
    let at = near_base(world, 5, -10);
    let centre = build(world, "supply_centre", at);
    // Der Transporter soll die Rechnung nicht stören.
    let units = with_role(world, 0, Role::SupplyTruck);
    world.step(&[by(0, Command::Stop { units })]);
    build_anywhere(world, "power_plant");
    let at = field(world);
    (centre, build(world, "oil_derrick", at))
}

fn connect(world: &mut World, well: EntityId) {
    world.step(&[by(0, Command::Pipeline { structure: well })]);
    run_until(world, 4 * MINUTE, |w| {
        w.structure(well).unwrap().well.connected
    });
}

fn pipes(world: &World) -> Vec<EntityId> {
    let pipes = world.structures().iter().filter(|s| s.feeds.is_some());
    pipes.map(|s| s.id).collect()
}

fn supplies(world: &World) -> u32 {
    world.player(ME).unwrap().supplies
}

/// Einnahmen in so vielen Ticks.
fn income(world: &mut World, ticks: u32) -> u32 {
    let before = supplies(world);
    for _ in 0..ticks {
        world.step(&[]);
    }
    supplies(world) - before
}

#[test]
fn wells_stand_only_on_oil_fields_and_nothing_else_does() {
    let world = peaceful();
    let field = field(&world);
    let view = world.view(ME).unwrap();
    let known: Vec<Vec2> = view.oil_fields().collect();
    assert_eq!(known, [field], "die anderen sind noch nicht erkundet");

    let well = structure_kind(&world, "oil_derrick");
    let plant = structure_kind(&world, "power_plant");
    let facing = Facing::South;
    let beside = field + Vec2::from_metres(12, -8);
    // Der Turm springt auf das Feld, solange die Maus in der Nähe ist.
    let site = world.nearest_site(ME, well, beside, facing);
    assert_eq!(site.unwrap(), Area::around(field, FIELD_SIZE));
    let refusal = world.nearest_site(ME, well, near_base(&world, 0, -8), facing);
    assert_eq!(refusal.unwrap_err(), Refusal::NoOil);
    let refusal = world.placement(ME, plant, field, facing);
    assert_eq!(refusal.unwrap_err(), Refusal::OnOilField);
    // Ein unbekanntes Feld verrät sich nicht.
    let hidden = world.map().oil_fields().iter().find(|f| **f != field);
    let refusal = world.nearest_site(ME, well, *hidden.unwrap(), facing);
    assert_eq!(refusal.unwrap_err(), Refusal::Unexplored);
}

#[test]
fn a_well_pumps_without_trucks_and_a_pipeline_makes_it_pump_more() {
    let mut world = peaceful();
    let (_, well) = with_well(&mut world);
    let kind = structure_kind(&world, "oil_derrick");
    let rates = world.rules().structures[kind].well.unwrap();
    assert_eq!(income(&mut world, 2 * MINUTE), 2 * rates.income_per_min);
    let delivered = Event::Delivered {
        by: well,
        supplies: 100,
    };
    run_until(&mut world, MINUTE, |w| w.events().contains(&delivered));

    let plan = world.plan_pipeline(ME, well).unwrap();
    assert!(!plan.is_repair);
    assert!((100..=600).contains(&plan.cost), "{}", plan.cost);
    let before = supplies(&world);
    world.step(&[by(0, Command::Pipeline { structure: well })]);
    assert_eq!(supplies(&world), before - plan.cost);
    connect(&mut world, well);
    let problem = world.plan_pipeline(ME, well).unwrap_err();
    assert_eq!(problem, PipelineProblem::Complete);
    assert_eq!(income(&mut world, 2 * MINUTE), 2 * rates.piped_per_min);
    let record = world.player(ME).unwrap().record.delivered;
    assert!(record > 3000, "zählt als Lieferung: {record}");
}

#[test]
fn a_well_stands_still_without_power() {
    let mut world = peaceful();
    with_well(&mut world);
    let full = income(&mut world, MINUTE);
    let plant = structure_kind(&world, "power_plant");
    let mut structures = world.structures().iter();
    let structure = structures.find(|s| s.kind == plant).unwrap().id;
    world.step(&[by(0, Command::Sell { structure })]);
    let short = income(&mut world, MINUTE);
    assert!(short < full, "{short} von {full}");
}

#[test]
fn a_broken_pipeline_can_be_repaired() {
    let mut world = world_with(|s| s.supplies = 50_000);
    let (_, well) = with_well(&mut world);
    connect(&mut world, well);
    let whole = pipes(&world).len();
    let engineers = with_role(&world, 0, Role::Engineer);
    let (to, attack) = (Vec2::from_metres(12, 12), false);
    let units = engineers.clone();
    world.step(&[by(0, Command::Move { units, to, attack })]);

    // Gegnerische Panzer schießen ein Loch hinein.
    let target = pipes(&world)[whole / 2];
    let units = with_role(&world, 1, Role::MainBattleTank);
    let to = world.structure(target).unwrap().area.centre();
    let broken = Event::Pipeline {
        structure: well,
        connected: false,
    };
    world.step(&[by(
        1,
        Command::Move {
            units: units.clone(),
            to,
            attack: false,
        },
    )]);
    run_until(&mut world, 3 * MINUTE, |w| {
        let view = w.view(PlayerId(1)).unwrap();
        view.structure(target).is_some()
    });
    world.step(&[by(1, Command::Attack { units, target })]);
    run_until(&mut world, 2 * MINUTE, |w| w.events().contains(&broken));
    assert!(pipes(&world).len() < whole);
    assert!(world.structure(well).is_some(), "der Turm fördert weiter");
    assert_eq!(world.player(PlayerId(1)).unwrap().points, 0, "kein Gebäude");

    let units = units_of(&world, 1);
    let to = world.map().starts()[1];
    let attack = false;
    world.step(&[by(1, Command::Move { units, to, attack })]);
    for _ in 0..MINUTE {
        world.step(&[]);
    }
    let plan = world.plan_pipeline(ME, well).unwrap();
    assert!(plan.is_repair);
    assert!(plan.cost > 0, "nur die fehlenden Stücke");
    connect(&mut world, well);
    assert_eq!(pipes(&world).len(), whole);
}

#[test]
fn pipelines_are_flat_and_end_with_their_well() {
    let mut world = peaceful();
    let (_, well) = with_well(&mut world);
    connect(&mut world, well);
    let places = pipes(&world).into_iter();
    let places: Vec<Vec2> = places
        .map(|id| world.structure(id).unwrap().area.centre())
        .collect();
    let mut open = places.iter().filter(|at| world.map().is_open(**at));
    assert!(open.next().is_some(), "man fährt darüber hinweg");
    let plant = structure_kind(&world, "power_plant");
    let refusal = |at: &Vec2| world.placement(ME, plant, *at, Facing::South).err();
    let mut refusals = places.iter().filter_map(refusal);
    assert!(refusals.any(|r| r == Refusal::OnPipeline));
    // Niemand legt einzelne Stücke an.
    let pipeline = structure_kind(&world, "pipeline");
    let at = near_base(&world, 0, -8);
    let refusal = world.placement(ME, pipeline, at, Facing::South);
    assert_eq!(refusal.unwrap_err(), Refusal::Unknown);

    world.step(&[by(0, Command::Sell { structure: well })]);
    assert!(pipes(&world).is_empty());
}

#[test]
fn a_pipeline_needs_a_centre_an_engineer_and_supplies() {
    let mut world = peaceful();
    let at = field(&world);
    let site = place(&mut world, "oil_derrick", at);
    let problem = |w: &World| w.plan_pipeline(ME, site).unwrap_err();
    assert_eq!(
        problem(&world),
        PipelineProblem::NoWell,
        "erst eine Baustelle"
    );
    run_until(&mut world, MINUTE, |w| is_complete(w, site));
    assert_eq!(problem(&world), PipelineProblem::NoCentre);
    let at = near_base(&world, 9, 0);
    let centre = build(&mut world, "supply_centre", at);
    assert!(world.plan_pipeline(ME, site).is_ok());
    // Fremde können damit nichts anfangen.
    let foreign = world.plan_pipeline(PlayerId(1), site).unwrap_err();
    assert_eq!(foreign, PipelineProblem::NoWell);

    connect(&mut world, site);
    world.step(&[by(0, Command::Sell { structure: centre })]);
    world.step(&[]);
    assert!(!world.structure(site).unwrap().well.connected);
    assert_eq!(problem(&world), PipelineProblem::NoCentre);
}

/// Baut das Gebäude am nächsten freien Platz bei der Basis.
fn build_anywhere(world: &mut World, id: &str) -> EntityId {
    build_near(world, id, near_base(world, 0, 0))
}

/// Baut das Gebäude an dem freien Platz im Umkreis der Basis, der `goal` am nächsten liegt.
fn build_near(world: &mut World, id: &str, goal: Vec2) -> EntityId {
    let kind = structure_kind(world, id);
    let line = -20..=20;
    let steps = line.clone().flat_map(|y| line.clone().map(move |x| (x, y)));
    let mut sites: Vec<Vec2> = steps.map(|(x, y)| near_base(world, x, y)).collect();
    sites.sort_by_key(|at| (*at - goal).length());
    let mut sites = sites.into_iter();
    let at = sites.find(|at| world.placement(ME, kind, *at, Facing::South).is_ok());
    let at = at.unwrap();
    build(world, id, at)
}

/// Baut alles bis zur Abwurfzone, der Strom reicht. Sie liegt weit weg vom Kartenrand.
fn with_zone(world: &mut World) -> EntityId {
    let at = near_base(world, 9, 0);
    build(world, "supply_centre", at);
    let units = with_role(world, 0, Role::SupplyTruck);
    world.step(&[by(0, Command::Stop { units })]);
    for id in ["power_plant", "power_plant", "vehicle_factory", "airfield"] {
        build_anywhere(world, id);
    }
    build_near(world, "drop_zone", near_base(world, 8, -20))
}

#[test]
fn planes_drop_supplies_and_leave_again() {
    for faction in Faction::ALL {
        let mut world = world_with(|s| {
            s.players.truncate(1);
            s.players[0] = faction;
            s.supplies = 50_000;
            set_count(s, Role::MainBattleTank, 0);
            set_count(s, Role::InfantryFightingVehicle, 0);
        });
        let zone = with_zone(&mut world);
        let kind = structure_kind(&world, "drop_zone");
        let airdrop = world.rules().structures[kind].airdrop.unwrap();
        let planes = |w: &World| with_role(w, 0, Role::CargoPlane);
        let waited = run_until(&mut world, 3 * MINUTE, |w| !planes(w).is_empty());
        assert!(
            waited.abs_diff(airdrop.interval) < 5,
            "{faction:?}: {waited}"
        );

        // Es hört auf niemanden.
        let plane = planes(&world)[0];
        let start = world.unit(plane).unwrap().pos;
        assert!(!world.map().is_inside(start));
        let units = vec![plane];
        world.step(&[by(0, Command::Stop { units })]);
        let before = supplies(&world);
        run_until(&mut world, MINUTE, |w| {
            let dropped =
                |e: &Event| matches!(e, Event::Dropped { structure, .. } if *structure == zone);
            w.events().iter().any(dropped)
        });
        let above = world.unit(plane).unwrap().pos;
        let target = world.structure(zone).unwrap().area.centre();
        assert!((above - target).length() < 20, "{faction:?}");
        assert_eq!(supplies(&world), before, "die Kisten hängen noch am Schirm");
        run_until(&mut world, 10 * TICKS_PER_SECOND, |w| supplies(w) > before);
        assert_eq!(supplies(&world), before + airdrop.supplies);
        run_until(&mut world, MINUTE, |w| w.unit(plane).is_none());
    }
}

#[test]
fn a_plane_shot_down_delivers_nothing() {
    let mut world = world_with(|s| {
        s.supplies = 50_000;
        for squad in &mut s.army {
            squad.count = u32::from(squad.role == Role::Engineer);
        }
        s.army.push(rts_sim::scenario::Squad {
            role: Role::AirDefence,
            count: 3,
        });
    });
    let zone = with_zone(&mut world);
    // Die gegnerische Flugabwehr stellt sich unter die Einflugschneise.
    let units = with_role(&world, 1, Role::AirDefence);
    let to = world.structure(zone).unwrap().area.centre() + Vec2::from_metres(24, 0);
    let attack = false;
    let hunters = units.clone();
    world.step(&[by(1, Command::Move { units, to, attack })]);
    run_until(&mut world, 2 * MINUTE, |w| {
        let near = |id: &EntityId| {
            w.unit(*id)
                .is_none_or(|u| u.pos.is_within(to, Fx::from_num(40)))
        };
        hunters.iter().all(near)
    });
    // Die eigene Flugabwehr hält sich heraus, damit es eine klare Sache ist.
    let units = with_role(&world, 0, Role::AirDefence);
    let to = Vec2::from_metres(20, 20);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    let mut delivered = 0;
    let mut lost = 0;
    for _ in 0..5 * MINUTE {
        let planes = with_role(&world, 0, Role::CargoPlane);
        world.step(&[]);
        for event in world.events() {
            match event {
                Event::Delivered { by, .. } if *by == zone => delivered += 1,
                Event::Destroyed { id, .. } if planes.contains(id) => lost += 1,
                _ => {}
            }
        }
    }
    assert!(lost > 0, "die Flugabwehr trifft");
    assert!(delivered < 2, "{delivered} trotz Flugabwehr");
}
