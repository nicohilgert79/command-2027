// SPDX-License-Identifier: GPL-3.0-or-later
//! Verkehr: vorausschauen, ausweichen, bremsen, Platz machen.
//!
//! Jedes Fahrzeug probiert in jedem Tick einige Richtungen und Geschwindigkeiten durch und schätzt,
//! wie nahe es dabei den anderen in den nächsten anderthalb Sekunden käme. Alle weichen lieber zur
//! selben Seite aus, deshalb kommen Entgegenkommende aneinander vorbei. Welche das ist, spiegelt sich
//! mit der Karte ([`Map::is_mirrored`]), sonst wären gespiegelte Startplätze nicht gleich viel wert.

use serde::{Deserialize, Serialize};

use std::cell::RefCell;

use super::{EntityId, Order, TICKS_PER_SECOND, Teams, Unit};
use crate::map::{Gait, Map, PARKING_DISTANCE};
use crate::num::{Fx, Vec2, percent};
use crate::rules::{Mobility, Role, Rules, UnitType};

/// So weit schaut ein Fahrer voraus.
const LOOK_AHEAD: Fx = Fx::const_from_int(20);
/// So viele Ticks rechnet er voraus.
const HORIZON: Fx = Fx::const_from_int(45);
/// Seitlicher Abstand, den er zu anderen halten will.
const MARGIN: Fx = Fx::lit("0.6");
/// Kosten einer Berührung, verglichen mit denen für Umweg und Bremsen.
const COLLISION: i32 = 250;
/// Ersparnis, wenn er bei der Seite bleibt, zu der er schon ausweicht.
const RESOLVE: i32 = 24;
/// Kosten einer Drehung um 90 Grad. Sonst pendelt die Wanne beim Ausweichen hin und her.
const TURNING: Fx = Fx::const_from_int(60);
/// So viele Meter muss die Fahrbahn für die Mitten zweier Fahrzeuge breit sein.
const PASSING_ROOM: i32 = 5;
/// Ab diesen Kosten bittet ein Fahrer andere um Platz.
const NUISANCE: i32 = 45;
/// Wer im Weg steht, wird aus dieser Entfernung gebeten, Platz zu machen.
const ASK_DISTANCE: Fx = Fx::const_from_int(14);
/// So viel weiter als nötig fährt er zur Seite.
const SPARE: Fx = Fx::const_from_int(1);
/// So lange wartet, wer Platz gemacht hat, bevor er zurückkehrt.
const ASIDE_TICKS: u32 = 2 * TICKS_PER_SECOND;

/// Abweichung vom geraden Weg: Kosinus, Sinus und Kosten. Positiv ist die Seite, zu der alle lieber ausweichen.
const SWERVES: [(Fx, Fx, i32); 9] = [
    (Fx::ONE, Fx::ZERO, 0),
    (Fx::lit("0.940"), Fx::lit("0.342"), 12),
    (Fx::lit("0.940"), Fx::lit("-0.342"), 20),
    (Fx::lit("0.766"), Fx::lit("0.643"), 26),
    (Fx::lit("0.766"), Fx::lit("-0.643"), 36),
    (Fx::lit("0.423"), Fx::lit("0.906"), 50),
    (Fx::lit("0.423"), Fx::lit("-0.906"), 62),
    (Fx::ZERO, Fx::ONE, 78),
    (Fx::ZERO, Fx::NEG_ONE, 92),
];
/// Tempo in Prozent und Kosten.
const PACES: [(i32, i32); 2] = [(100, 0), (45, 32)];
const STOPPING: i32 = 200;
/// So viel kostet Stehenbleiben höchstens mehr, je länger es dauert.
const IMPATIENCE: u32 = 200;
/// Kosten, wenn in dieser Entfernung in Metern ein Hindernis liegt.
const PROBES: [(i32, i32); 3] = [(3, 700), (6, 220), (9, 60)];

/// Umriss eines Fahrzeugs von oben: zwei Kreise hintereinander. Trupps und Fluggeräte sind rund.
#[derive(Clone, Copy, Debug)]
pub(super) struct Shape {
    /// Halbe Breite
    pub width: Fx,
    /// Halbe Länge
    pub length: Fx,
}

impl Shape {
    pub fn of(kind: &UnitType) -> Self {
        let length = kind.radius;
        let is_long = matches!(kind.mobility, Mobility::Tracked | Mobility::Wheeled);
        let width = if is_long { length * 11 / 20 } else { length };
        Self { width, length }
    }

    /// Mittelpunkte der beiden Kreise
    fn centres(self, pos: Vec2, heading: Vec2) -> [Vec2; 2] {
        let reach = heading * (self.length - self.width);
        [pos + reach, pos - reach]
    }
}

/// Wie tief sich zwei Umrisse überlappen und in welche Richtung der zweite weichen müsste.
pub(super) fn overlap(
    (a, a_pos, a_heading): (Shape, Vec2, Vec2),
    (b, b_pos, b_heading): (Shape, Vec2, Vec2),
) -> Option<(Vec2, Fx)> {
    let far = a.length + b.length;
    let delta = b_pos - a_pos;
    if delta.x.abs() >= far || delta.y.abs() >= far {
        return None;
    }
    let gap = a.width + b.width;
    let mut deepest: Option<(Vec2, Fx)> = None;
    for from in a.centres(a_pos, a_heading) {
        for to in b.centres(b_pos, b_heading) {
            let delta = to - from;
            let distance = delta.length();
            if distance >= gap || deepest.is_some_and(|(_, depth)| depth >= gap - distance) {
                continue;
            }
            let normal = if distance == 0 {
                Vec2::from_metres(1, 0)
            } else {
                delta / distance
            };
            deepest = Some((normal, gap - distance));
        }
    }
    deepest
}

/// Was ein Fahrer von einem anderen Fahrzeug weiß.
struct Car {
    id: EntityId,
    team: usize,
    pos: Vec2,
    velocity: Vec2,
    heading: Vec2,
    shape: Shape,
    /// Hat einen Weg vor sich, auch wenn es gerade wartet.
    is_going: bool,
    /// Steht untätig herum und kann Platz machen.
    can_yield: bool,
}

/// Weniger gilt nicht als vorangekommen.
const PROGRESS: Fx = Fx::const_from_int(3);
/// Ab diesem Tempo in Metern je Tick rollt ein Fahrzeug.
const ROLLING: Fx = Fx::lit("0.04");

/// So lange wartet jemand höchstens an einer Engstelle.
const STANDOFF: u32 = 30;

/// Bitte an ein untätiges Fahrzeug, Platz zu machen
struct Request {
    who: EntityId,
    /// Ort und Fahrtrichtung dessen, der vorbei will.
    from: Vec2,
    aim: Vec2,
    /// Nötiger Abstand von seinem Weg
    gap: Fx,
}

/// Die Karte mit allen, die am Boden unterwegs sind.
pub(super) struct Road<'a> {
    pub map: &'a Map,
    teams: Teams,
    cars: Vec<Car>,
    requests: RefCell<Vec<Request>>,
}

/// Was ein Fahrer als Nächstes tut.
pub(super) struct Course {
    pub direction: Vec2,
    /// Tempo in Prozent des Möglichen
    pub pace: i32,
}

/// Zustand am Steuer
#[derive(Clone, Debug, Default, Hash, Serialize, Deserialize)]
pub(super) struct Helm {
    /// Seite, zu der die Einheit gerade ausweicht: 1 rechts, -1 links.
    swerve: i32,
    /// So viele Ticks noch gilt sie als vom Weg abgekommen.
    pub dodging: u32,
    /// Seit so vielen Ticks
    pub astray: u32,
    /// Rückwärtsgang
    pub reversing: bool,
    /// Es geht rückwärts bis ans Ziel, nicht nur zum Wenden.
    pub backs_in: bool,
    /// So viele Ticks lang bleibt sie im Vorwärtsgang, weil hinter ihr kein Platz war.
    pub forward: u32,
    /// Sie dreht sich auf der Stelle.
    pub turning: bool,
    /// So viele Ticks lang setzt sie noch zurück, weil es vorne nicht weiterging.
    pub backing: u32,
    /// Hier war sie zuletzt gut vorangekommen, und so lange ist das her.
    mark: Vec2,
    pub stalled: u32,
    /// Seit so vielen Ticks ist sie fast am Ziel.
    pub arriving: u32,
    /// Sie wartet, weil andere im Weg sind.
    pub waits: bool,
    pub aside: Option<Aside>,
}

/// Platz machen und danach zurückkehren
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub(super) struct Aside {
    pub path: Vec<Vec2>,
    pub wait: u32,
}

impl Helm {
    /// Zählt, wie lange die Einheit schon auf der Stelle tritt: je Tick 1, wenn sie dabei rangiert,
    /// und 2, wenn sie steht.
    /// Außerdem, wie lange sie schon fast am Ziel ist.
    pub fn watch_progress(&mut self, pos: Vec2, speed: Fx, arriving: bool) {
        self.arriving = if arriving { self.arriving + 1 } else { 0 };
        if pos.is_within(self.mark, PROGRESS) {
            let is_busy = speed > ROLLING || self.turning;
            self.stalled += if is_busy { 1 } else { 2 };
        } else {
            self.mark = pos;
            self.stalled = 0;
        }
    }
}

fn dot(a: Vec2, b: Vec2) -> Fx {
    a.x * b.x + a.y * b.y
}

/// Wie weit ein Umriss quer und längs zu `direction` reicht
fn extent(shape: Shape, heading: Vec2, direction: Vec2) -> (Fx, Fx) {
    let more = shape.length - shape.width;
    let along = dot(heading, direction).abs();
    let across = dot(heading, direction.perp()).abs();
    (shape.width + more * across, shape.width + more * along)
}

impl<'a> Road<'a> {
    pub fn new(map: &'a Map, rules: &Rules, teams: Teams, units: &[Unit]) -> Self {
        let on_ground = units.iter().filter(|u| !rules.units[u.kind].flies());
        let cars = on_ground.filter(|u| u.is_outside()).map(|unit| {
            let is_idle = matches!(unit.order, Order::Idle);
            let is_free = unit.gun.target.is_none() && !unit.habits.holds;
            let gait = rules.units[unit.kind].gait();
            Car {
                id: unit.id,
                team: teams.of(unit.owner),
                pos: unit.pos,
                velocity: unit.velocity,
                heading: unit.heading.unit(),
                shape: Shape::of(&rules.units[unit.kind]),
                is_going: unit.helm.waits || unit.speed > 0,
                can_yield: unit.is_real() && is_idle && is_free && map.is_open_for(unit.pos, gait),
            }
        });
        Self {
            map,
            teams,
            cars: cars.collect(),
            requests: RefCell::default(),
        }
    }

    /// Wählt Richtung und Tempo auf dem Weg zu einem Punkt in Richtung `aim`, der `distance` Meter
    /// entfernt ist. `is_far` heißt, dass die Einheit nicht gerade an ihrem Ziel ankommt.
    pub fn steer(
        &self,
        me: &mut Unit,
        kind: &UnitType,
        aim: Vec2,
        distance: Fx,
        is_far: bool,
    ) -> Course {
        let straight = Course {
            direction: aim,
            pace: 100,
        };
        me.helm.waits = false;
        me.helm.dodging = me.helm.dodging.saturating_sub(1);
        me.helm.astray = if me.helm.dodging > 0 {
            me.helm.astray + 1
        } else {
            0
        };
        if kind.flies() || Road::is_in_trench(self.map, kind, me.pos) {
            return straight;
        }
        let shape = Shape::of(kind);
        let near: Vec<&Car> = (self.cars.iter())
            .filter(|c| c.id != me.id && c.pos.is_within(me.pos, LOOK_AHEAD))
            .filter(|c| me.squeeze == 0 || c.team != self.teams.of(me.owner))
            .filter(|c| dot(c.pos - me.pos, aim) > -shape.length)
            .collect();
        if near.is_empty() {
            me.helm.swerve = 0;
            return straight;
        }
        // Im Tor eines Gebäudes geht es nur geradeaus. Wer davor steht, soll weg.
        let gait = kind.gait();
        if !self.map.is_open_for(me.pos, gait) {
            self.ask(me, shape, aim, &near);
            return straight;
        }
        if near.iter().any(|c| self.goes_first(c, me, aim)) {
            me.helm.waits = true;
            return Course {
                direction: aim,
                pace: 0,
            };
        }

        // Durch eine Wand geht es nur, wenn der Weg dorthin führt, nicht um jemandem auszuweichen.
        let ahead = (0..4).map(|i| me.pos + aim * Fx::from_num(i * 4));
        let breaks_in = ahead.into_iter().any(|at| self.map.walls_at(at).is_some());
        let gait = if breaks_in { gait } else { gait.sparing() };
        let top = percent(kind.speed, me.pace);
        let mut best = (i32::MAX, 0, straight);
        let nose = me.heading.unit();
        let front = if me.helm.reversing { -nose } else { nose };
        // Auf den letzten Metern gibt es nichts mehr zu umfahren.
        let choices = if distance < shape.length {
            1
        } else {
            SWERVES.len()
        };
        let hand = if self.map.is_mirrored(me.pos) { -1 } else { 1 };
        for (index, (cos, sin, detour)) in SWERVES.into_iter().take(choices).enumerate() {
            let sin = sin * hand;
            let direction = aim * cos + aim.perp() * sin;
            let side = sin.signum().to_num::<i32>();
            let mut base = detour + self.blocked(me.pos, direction, distance, gait);
            if side != 0 && side == me.helm.swerve {
                base -= RESOLVE;
            }
            base += ((Fx::ONE - dot(front, direction)) * TURNING).to_num::<i32>();
            // Je länger er schon steht, desto enger fährt er lieber vorbei.
            let patience = STOPPING + me.helm.stalled.min(IMPATIENCE).cast_signed();
            let stop = (index == 0).then_some((0, patience));
            for (pace, delay) in PACES.into_iter().chain(stop) {
                let cost = base + delay;
                if cost >= best.0 {
                    continue;
                }
                let step = direction * percent(top, pace);
                let risk: i32 = near
                    .iter()
                    .map(|c| c.risk(me.pos, shape, direction, step))
                    .sum();
                if cost + risk < best.0 {
                    best = (cost + risk, side, Course { direction, pace });
                }
            }
        }
        let (cost, side, course) = best;
        // Um einen einzelnen Wagen auf freiem Feld fährt man herum.
        if is_far && cost >= NUISANCE {
            self.ask(me, shape, aim, &near);
        }
        me.helm.swerve = side;
        if side != 0 {
            me.helm.dodging = 2 * TICKS_PER_SECOND;
        }
        me.helm.waits = course.pace == 0;
        course
    }

    /// Im Graben drücken sich Trupps aneinander vorbei, statt über die Brustwehr auszuweichen.
    pub fn is_in_trench(map: &Map, kind: &UnitType, pos: Vec2) -> bool {
        kind.gait() == Gait::Walking && map.has_trench(pos)
    }

    /// Kosten für Hindernisse auf den nächsten Metern in dieser Richtung
    fn blocked(&self, from: Vec2, direction: Vec2, distance: Fx, gait: Gait) -> i32 {
        let probes = PROBES
            .into_iter()
            .take_while(|(reach, _)| distance >= *reach);
        let mut hits = probes.filter(|(reach, _)| {
            let at = from + direction * Fx::from_num(*reach);
            !self.map.is_open_for(at, gait)
        });
        hits.next().map_or(0, |(_, cost)| cost)
    }

    /// Bittet untätige Fahrzeuge des eigenen Teams auf dem geraden Weg um Platz.
    fn ask(&self, me: &Unit, shape: Shape, aim: Vec2, near: &[&Car]) {
        for car in near
            .iter()
            .filter(|c| c.can_yield && c.team == self.teams.of(me.owner))
        {
            let way = car.pos - me.pos;
            let gap = shape.width + car.shape.length + MARGIN;
            if (Fx::ZERO..ASK_DISTANCE).contains(&dot(way, aim)) && dot(way, aim.perp()).abs() < gap
            {
                self.requests.borrow_mut().push(Request {
                    who: car.id,
                    from: me.pos,
                    aim,
                    gap,
                });
            }
        }
    }

    /// Führt der Weg durch eine Engstelle, durch die nur einer passt, und ist der Entgegenkommende
    /// näher daran?
    fn goes_first(&self, car: &Car, me: &Unit, aim: Vec2) -> bool {
        let way = car.pos - me.pos;
        let is_oncoming = car.is_going && dot(car.heading, aim) < Fx::lit("-0.4");
        if !is_oncoming || dot(way, aim) <= 0 || self.is_narrow(me.pos, aim) {
            return false;
        }
        // Kommt der andere nicht, hat das Warten keinen Sinn.
        if me.helm.stalled > STANDOFF {
            return false;
        }
        let spots = (1..=3).map(|i| me.pos + aim * Fx::from_num(i * 4));
        let Some(spot) = spots.into_iter().find(|p| self.is_narrow(*p, aim)) else {
            return false;
        };
        let distance = |from: Vec2| ((spot - from).length().to_num::<i32>() + 2) / 4;
        (distance(car.pos), car.id) < (distance(me.pos), me.id)
    }

    /// Ist hier nur Platz für ein Fahrzeug? Gemessen wird, wo sich ihre Mitten aufhalten können.
    fn is_narrow(&self, at: Vec2, aim: Vec2) -> bool {
        let room = |side: i32| {
            let is_open = |i: &i32| self.map.is_open(at + aim.perp() * Fx::from_num(i * side));
            (1..=PASSING_ROOM).take_while(is_open).count() as i32
        };
        room(1) + room(-1) < PASSING_ROOM
    }

    /// Steht dort schon ein anderer?
    pub fn is_taken(&self, place: Vec2, me: EntityId) -> bool {
        let mut others = self.cars.iter().filter(|c| c.id != me && !c.is_going);
        others.any(|c| c.pos.is_within(place, PARKING_DISTANCE))
    }

    /// Rückt niemand nach, wenn die Einheit ein Stück in diese Richtung fährt?
    pub fn is_free(&self, me: &Unit, kind: &UnitType, direction: Vec2, reach: Fx) -> bool {
        let shape = Shape::of(kind);
        let end = me.pos + direction * reach;
        let gait = kind.gait();
        self.map.is_open_for(end, gait)
            && (self.map).is_open_for(me.pos + direction * (reach / 2), gait)
            && !self.cars.iter().any(|c| {
                let way = c.pos - me.pos;
                c.id != me.id
                    && c.pos.is_within(end, shape.length + c.shape.length)
                    && dot(way, direction) > 0
                    && dot(way, direction.perp()).abs() < shape.width + c.shape.length
            })
    }

    /// Lässt alle Gebetenen zur Seite fahren.
    pub fn grant(self, units: &mut [Unit], rules: &Rules) {
        for request in self.requests.take() {
            let index = units.binary_search_by_key(&request.who, |u| u.id);
            let Ok(index) = index else {
                continue;
            };
            if let Some(aside) = &mut units[index].helm.aside {
                aside.wait = ASIDE_TICKS;
                // Steht er schon beiseite und trotzdem im Weg, etwa hinter einer Ecke, geht er weiter.
                if !aside.path.is_empty() {
                    continue;
                }
            }
            let Unit { pos, kind, .. } = units[index];
            let across = request.aim.perp();
            let offset = dot(pos - request.from, across);
            // Zur näheren Seite, notfalls zur anderen oder ein Stück voraus
            let near_side = if offset < 0 { -1 } else { 1 };
            let spots = [0, 6, 12, 18].into_iter().flat_map(|ahead| {
                [near_side, -near_side].map(|side| {
                    let ahead = request.aim * Fx::from_num(ahead);
                    pos + ahead + across * ((request.gap + SPARE) * side - offset)
                })
            });
            let own = Shape::of(&rules.units[kind]);
            let gait = rules.units[kind].gait();
            let mut spots = spots;
            let spot = spots.find(|spot| {
                let is_taken = |u: &Unit| {
                    let other = Shape::of(&rules.units[u.kind]);
                    u.id != request.who
                        && u.is_outside()
                        && !rules.units[u.kind].flies()
                        && u.pos.is_within(*spot, own.width + other.length)
                };
                self.map.is_path_clear(pos, &[*spot], gait) && !units.iter().any(is_taken)
            });
            if let Some(spot) = spot {
                units[index].helm.aside = Some(Aside {
                    path: vec![spot],
                    wait: ASIDE_TICKS,
                });
            }
        }
    }
}

impl Car {
    /// Wie nahe kommen sich beide in der nächsten Zeit, wenn der eine je Tick um `step` fährt?
    /// Gerechnet wird mit Ellipsen: Hintereinander brauchen Fahrzeuge mehr Platz als nebeneinander.
    fn risk(&self, from: Vec2, shape: Shape, direction: Vec2, step: Vec2) -> i32 {
        let (across, along) = extent(self.shape, self.heading, direction);
        let gap = shape.width + across + MARGIN;
        let squash = gap / (shape.length + along + MARGIN * 2);
        let right = direction.perp();
        let flat = |v: Vec2| Vec2::new(dot(v, direction) * squash, dot(v, right));
        let way = flat(self.pos - from);
        let closing = flat(step - self.velocity);
        let approach = dot(way, closing);
        if approach <= 0 {
            return 0;
        }
        let speed = dot(closing, closing);
        let time = if speed * HORIZON <= approach {
            HORIZON
        } else {
            approach / speed
        };
        let rest = way - closing * time;
        if !rest.is_within(Vec2::ZERO, gap) {
            return 0;
        }
        // Wer ohnehin schon dicht daneben fährt, bremst nur, wenn es noch enger wird.
        let depth = (gap.min(way.length()) - rest.length()) / gap;
        // Was bald geschieht, wiegt schwerer.
        let weight = Fx::ONE - time / HORIZON;
        (depth * weight * i64::from(COLLISION)).to_num()
    }
}

/// Diese Fluggeräte fliegen weit über allem anderen.
pub(super) fn is_high(kind: &UnitType) -> bool {
    kind.role == Role::CargoPlane || kind.is_jet()
}
