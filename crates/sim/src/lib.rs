// SPDX-License-Identifier: GPL-3.0-or-later
//! Deterministischer Simulationskern.
//!
//! Gleiche Regeln, gleiche Karte, gleicher Startwert und gleiche Befehle ergeben auf jedem
//! Rechner Tick für Tick denselben Zustand. Darauf bauen Mehrspieler (Lockstep) und Replays
//! auf. Deshalb gilt hier:
//!
//! - keine Fließkommazahlen, sondern Festkomma ([`num::Fx`]),
//! - keine Container mit zufälliger Reihenfolge,
//! - keine Uhrzeit, Zufall nur aus [`rng::Rng`],
//! - keine Abhängigkeit von Godot oder einer anderen Darstellung.
#![forbid(unsafe_code)]
#![deny(clippy::float_arithmetic, clippy::disallowed_types)]

pub mod bulk;
pub mod cells;
pub mod chronicle;
pub mod computer;
pub mod game;
pub mod ground;
pub mod hash;
pub mod map;
pub mod num;
pub mod projects;
pub mod rng;
pub mod rules;
pub mod scenario;
pub mod survey;
pub mod upgrades;
pub mod world;

pub use chronicle::{Chronicle, Clash, Deed, Moment, Sample};
pub use computer::{Computer, Difficulty, Focus, Stance, Strategy};
pub use game::{Change, Game, Marks, Opponent, Setup, Turn};
pub use map::{Area, Map};
pub use num::{Angle, Fx, Vec2};
pub use rules::Rules;
pub use scenario::Scenario;
pub use upgrades::Bonus;
pub use world::{Command, EntityId, Event, PlayerCommand, PlayerId, TICKS_PER_SECOND, View, World};
