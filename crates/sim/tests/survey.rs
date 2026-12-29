// SPDX-License-Identifier: GPL-3.0-or-later
//! Prüfung eigener Karten, bevor jemand darauf spielt.

mod common;

use common::*;
use rts_sim::survey::{Survey, is_lopsided, survey, trial};
use rts_sim::{Map, Vec2, World};

/// Freies Feld mit je einem Objekt an diesen Zellen
fn field(width: usize, height: usize, objects: &[(char, usize, usize)]) -> Vec<Vec<char>> {
    let mut rows = vec![vec!['.'; width]; height];
    for (symbol, x, y) in objects {
        rows[*y][*x] = *symbol;
    }
    rows
}

fn check(rows: &[Vec<char>]) -> Survey {
    let lines: Vec<String> = rows.iter().map(|r| r.iter().collect()).collect();
    survey(&rules(), &lines.join("\n"), "headquarters")
}

const FAIR: [(char, usize, usize); 6] = [
    ('1', 12, 30),
    ('2', 67, 29),
    ('$', 22, 20),
    ('$', 57, 39),
    ('o', 20, 45),
    ('o', 59, 14),
];

#[test]
fn a_symmetrical_map_has_nothing_to_complain_about() {
    let result = check(&field(80, 60, &FAIR));
    assert_eq!(result.remarks, []);
    let [a, b] = result.prospects[..] else {
        panic!("{:?}", result.prospects)
    };
    assert!(a.depot.unwrap().abs_diff(b.depot.unwrap()) < 12);
    assert!(a.enemy.unwrap() > 150 && a.room > 500, "{a:?}");
    assert_eq!(a.landmark, None);
}

/// Jeder Fehler nennt die Stelle, an der er zu sehen ist.
#[test]
fn it_names_what_makes_a_map_unplayable() {
    let complains = |rows: &[Vec<char>], word: &str| {
        let result = check(rows);
        assert!(!result.is_playable(), "{word}");
        let found = result.remarks.iter().find(|r| r.text.contains(word));
        let found = found.unwrap_or_else(|| panic!("{word}: {:?}", result.remarks));
        assert!(found.is_fatal);
        found.at
    };
    assert!(complains(&field(80, 60, &FAIR[..1]), "Startplätze").is_none());
    assert!(complains(&vec![vec!['.'; 5]; 5], "erlaubt").is_none());
    let mut rows = field(80, 60, &FAIR);
    rows[40][60] = '#';
    let at = complains(&rows, "zu wenig Platz").unwrap();
    assert!(
        at.is_within(
            rts_sim::Vec2::from_metres(230, 158),
            rts_sim::Fx::from_num(4)
        ),
        "{at:?}"
    );
    rows[40][60] = 'X';
    complains(&rows, "Unbekanntes Zeichen");

    let mut rows = field(80, 60, &FAIR);
    for row in &mut rows {
        row[40] = '~';
    }
    complains(&rows, "kein Weg zu Platz 1");
    let mut rows = field(80, 60, &FAIR);
    for (y, row) in rows.iter_mut().enumerate() {
        for (x, cell) in row.iter_mut().enumerate() {
            if (x.abs_diff(57) == 9 && y.abs_diff(39) <= 8)
                || (y.abs_diff(39) == 8 && x.abs_diff(57) <= 9)
            {
                *cell = '#';
            }
        }
    }
    complains(&rows, "Nachschublager: Hierher führt kein Weg");
}

#[test]
fn it_notices_who_is_worse_off() {
    let mut objects = FAIR;
    objects[3] = ('$', 40, 48);
    let result = check(&field(80, 60, &objects));
    assert!(result.is_playable());
    let texts: Vec<&str> = result.remarks.iter().map(|r| r.text.as_str()).collect();
    assert!(
        texts
            .iter()
            .any(|t| t.starts_with("Startplatz 2: ") && t.contains("nächsten Nachschublager")),
        "{texts:?}"
    );
}

#[test]
fn trials_name_the_winning_place() {
    let rules = std::sync::Arc::new(rules());
    let rows: Vec<String> = field(80, 60, &FAIR)
        .iter()
        .map(|r| r.iter().collect())
        .collect();
    let text = rows.join("\n");
    let winner = trial(&rules, &scenario(), &text, 3, || true).unwrap();
    assert!(winner.is_some_and(|place| place < 2));
    assert_eq!(
        winner,
        trial(&rules, &scenario(), &text, 3, || true).unwrap()
    );
    // Abgebrochen gibt es keinen Sieger.
    assert_eq!(
        trial(&rules, &scenario(), &text, 3, || false).unwrap(),
        None
    );
    assert!(!is_lopsided(&[11, 9]) && is_lopsided(&[30, 10]) && !is_lopsided(&[]));
}

/// Kaputte Dateien aus fremder Hand lassen das Spiel nicht abstürzen.
#[test]
fn rubbish_is_refused_without_a_crash() {
    let rules = rules();
    let mut rng = rts_sim::rng::Rng::new(5);
    let symbols: Vec<char> = ".#~f^=:hHRTPgKFEB$o123456789xÄ\n! \t0".chars().collect();
    for size in (0..1500).step_by(5) {
        let pick = |rng: &mut rts_sim::rng::Rng| symbols[rng.below(symbols.len() as u32) as usize];
        let text: String = (0..size).map(|_| pick(&mut rng)).collect();
        survey(&rules, &text, "headquarters");
        let rows: Vec<String> = text
            .replace(['\n', '!', 'x', 'Ä', ' ', '\t', '0'], ".")
            .chars()
            .collect::<Vec<_>>()
            .chunks_exact(30)
            .map(|r| r.iter().collect())
            .collect();
        survey(&rules, &rows.join("\n"), "headquarters");
    }
}

/// `%` ist ein Lager, das hochkant steht: Vermessung und Partie nehmen dieselbe Fläche.
#[test]
fn depots_can_stand_upright() {
    let turned: Vec<_> = FAIR
        .iter()
        .map(|&(symbol, x, y)| (if symbol == '$' { '%' } else { symbol }, x, y))
        .collect();
    let rows = field(80, 60, &turned);
    assert_eq!(check(&rows).remarks, []);
    let lines: Vec<String> = rows.iter().map(|r| r.iter().collect()).collect();
    let map = Map::from_text(&lines.join("\n")).unwrap();
    let world = World::new(std::sync::Arc::new(rules()), map, &scenario()).unwrap();
    assert_eq!(world.depots().len(), 2);
    for depot in world.depots() {
        assert_eq!(depot.area.size(), Vec2::from_metres(12, 20));
    }
}
