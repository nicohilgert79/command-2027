# Command 2000 (Arbeitstitel)

Echtzeitstrategie im Stil von Command & Conquer: Generals mit vier Fraktionen: USA, Europa,
China und Russland. Gebaut wird nur, was heute wirklich bei der Truppe ist. Zielsysteme sind
Windows, macOS und Linux.

**Stand:** erstes spielbares Gefecht mit Platzhaltergrafik. Fahrzeuge auswählen, bewegen und
kämpfen lassen, je Fraktion ein Kampf- und ein Schützenpanzer. Basisbau, Wirtschaft, Nebel des
Krieges und ein selbst angreifender Gegner fehlen noch.

## Starten

Nötig sind [Rust](https://rustup.rs), `curl` und `unzip`. Godot 4.7.2 lädt das Skript beim ersten
Mal selbst nach `.tools/`.

```sh
./run.sh          # spielen
./run.sh editor   # im Godot-Editor öffnen
./run.sh test     # alle Tests
```

Unter Windows die Befehle in der Git-Bash ausführen.

## Bedienung

| Eingabe | Wirkung |
|---|---|
| Linksklick, Rahmen | auswählen, mit Umschalt hinzufügen |
| Doppelklick | alle sichtbaren Fahrzeuge dieses Typs |
| Rechtsklick | bewegen oder angreifen |
| F, dann Linksklick | Angriffsmarsch |
| X, T | Halt, alle auswählen |
| Strg+1–9, 1–9 | Gruppe merken, Gruppe wählen |
| WASD, Pfeile, Bildschirmrand | Kamera verschieben |
| Q/E, mittlere Maustaste, Mausrad | Kamera drehen, zoomen |
| Esc | Pause |

## Aufbau

| Ordner | Inhalt |
|---|---|
| `crates/sim` | Simulationskern in Rust, ohne Godot und ohne Fließkommazahlen |
| `crates/bridge` | Verbindung zu Godot |
| `crates/headless` | Partien ohne Grafik: Vergleich zwischen Systemen, Rechenzeit |
| `game/data` | Einheiten, Waffen, Schadenstabelle, Szenario und Karten als Text |
| `game/scenes`, `game/scripts` | Darstellung und Bedienung in Godot |

Warum das so aufgeteilt ist, steht in [docs/architektur.md](docs/architektur.md).

## Neue Einheiten

Einheiten stehen in `game/data/units.ron`, Waffen in `weapons.ron`. Jede Einheit braucht unter
`reality` ihre echte Bewaffnung und eine Quelle dafür, dass sie bei der Truppe eingeführt ist.
Ohne diese Angaben lädt das Spiel nicht. Ihr Aussehen legt `game/scripts/vehicle_factory.gd` fest.

## Lizenz und Herkunft

GPL-3.0-or-later, siehe [LICENSE](LICENSE).

Vorbild für Architektur und Spielmechanik ist der von Electronic Arts unter GPLv3 veröffentlichte
[Quellcode von Generals](https://github.com/electronicarts/CnC_Generals_Zero_Hour). Bisher ist
kein Code daraus übernommen. Falls sich das ändert, müssen die betroffenen Dateien den
Urheberhinweis von EA und die Zusatzbedingungen aus dessen Lizenz tragen.

Dieses Projekt steht in keiner Verbindung zu Electronic Arts. „Command & Conquer“ ist eine Marke
von EA und darf im Namen des Spiels nicht vorkommen.
