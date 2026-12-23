# Architektur

## Grundsatz

Simulation und Darstellung sind getrennt. Der Kern in `crates/sim` kennt weder Godot noch
Bildrate, Maus oder Uhrzeit. Er nimmt Befehle entgegen und rechnet 30 Ticks pro Sekunde.

```
Eingabe → Commander (GDScript) → RtsSimulation (Brücke) → World::step (Kern)
Anzeige ← WorldView, Effects   ← Lage, Ereignisse       ← Zustand
```

Die Brücke überblendet zwischen den letzten beiden Ticks, dadurch läuft die Anzeige bei jeder
Bildrate flüssig.

## Determinismus

Im Mehrspielermodus sollen wie beim Vorbild nur Befehle übertragen werden (Lockstep). Dafür muss
jeder Rechner exakt dasselbe Ergebnis liefern. Im Original hing das an einer Einstellung der
x86-Gleitkommaeinheit, die es auf Apple Silicon nicht gibt. Im Kern gelten deshalb diese Regeln:

- Festkommazahlen (`Fx`, 32 Bit vor und nach dem Komma) statt `f32` und `f64`,
- Winkel als ganze Zahl, Sinus und Arkustangens per CORDIC,
- kein `HashMap`, keine Uhrzeit, Zufall nur aus dem Zufallsgenerator der Partie,
- bei Gleichstand entscheidet immer die Kennung der Einheit.

Clippy setzt die ersten Regeln durch (`crates/sim/src/lib.rs`, `crates/sim/clippy.toml`).
`World::state_hash` bildet eine Prüfsumme über den gesamten Zustand. Die CI spielt auf Linux,
Windows und macOS dieselben Partien und vergleicht die Prüfsummen.

## Ablauf eines Ticks

1. Befehle ausführen
2. Ziele wählen
3. Fahren, danach überlappende Fahrzeuge auseinanderschieben
4. Bauen und reparieren, Nachschub laden und abliefern, Fahrzeuge herstellen
5. Türme richten und feuern
6. Geschosse bewegen, Treffer auswerten
7. Zerstörte Einheiten und Gebäude entfernen

Der Code dazu liegt in `crates/sim/src/world.rs` und den Modulen `movement`, `combat`, `base` und
`supply`. Unzulässige Befehle bewirken nichts, denn im Mehrspielermodus kann ein Befehl eintreffen,
wenn das Gebäude schon zerstört oder der Nachschub schon ausgegeben ist.

## Basisbau und Wirtschaft

- **Bauplatz:** Zwischen Gebäuden und Hindernissen bleiben drei Zellen frei. So gibt es immer eine
  Fahrspur, und niemand kann sich einmauern. `World::placement` prüft den Platz und nennt den Grund
  einer Ablehnung, Vorschau und Baubefehl benutzen dieselbe Prüfung.
- **Tor:** Fahrzeuge verlassen ein Gebäude immer nach unten, passend zum Modell. Wer in einem Gebäude
  steht, fährt zuerst hinaus, auch nach einem Haltbefehl oder während eines Angriffsmarsches.
- **Nachschub:** Eine Kiste ist 75 wert, ein Transporter lädt vier. Rund um Lager und Zentrum sucht
  sich jeder einen eigenen Halteplatz. Ein Nachschubzentrum muss mindestens sieben Zellen vom Lager
  entfernt stehen, sonst könnten Transporter ohne Fahrt laden und abliefern.

## Computergegner

`crates/sim/src/computer.rs` liest den Spielzustand und gibt dieselben Befehle wie ein Mensch. Er
bekommt keinen zusätzlichen Nachschub und baut nicht schneller. Die Schwierigkeitsgrade unterscheiden
sich darin, wie oft er entscheidet, wie viel er ausbaut und wann er angreift. In jeder Runde

1. verteilt er Pioniere auf Baustellen und Schäden und untätige Transporter auf Lager,
2. gibt er Nachschub nach Dringlichkeit aus und spart auf den wichtigsten offenen Posten, solange
   Einnahmen hereinkommen,
3. wehrt er Fahrzeuge ab, die seinen Gebäuden zu nahe kommen, und schickt sonst eine Angriffswelle los,
   sobald genug Reserve beisammen ist.

Er rechnet mit denselben Regeln wie der Kern und kann im Mehrspielermodus auf jedem Rechner mitlaufen,
ohne dass seine Befehle übertragen werden.

`cargo run --release -p rts-headless -- duel --ticks 72000` lässt alle Fraktionen auf allen
Schwierigkeitsgraden gegeneinander spielen. Das hilft beim Ausbalancieren.

## Vergleich mit dem Original

| Thema | Generals | Hier |
|---|---|---|
| Takt | 30 Hz | 30 Hz |
| Regeln | INI-Dateien | RON-Dateien, beim Laden geprüft |
| Zahlen | `float` | Festkomma |
| Trennung von der Anzeige | über Header durchlässig | eigenes Crate, vom Compiler erzwungen |
| Wegfindung | A* auf einem Raster mit Zonen | A* auf einem Raster, Zonen bei Bedarf |
| Wirtschaft | Nachschublager, Transporter je Fraktion verschieden | Nachschublager, Transporter überall gleich stark |

## Bekannte Lücken

- Kosten, Bauzeiten, Trefferpunkte und Schaden sind Schätzwerte und nicht ausbalanciert. Spielt der
  Computer gegen sich selbst, gewinnt Europa die meisten Partien und Russland die wenigsten.
- Die Startplätze sind nicht ganz gleichwertig, weil alle Tore nach unten zeigen. Zwei gleiche Computer
  treffen immer im selben Moment aufeinander, dabei gewinnt unten links häufiger.
- Der Computer sieht die ganze Karte. Mit dem Nebel des Krieges muss er sich auf das beschränken, was
  seine Einheiten sehen.
- Alle Fraktionen bauen dieselben Gebäude, Strom gibt es noch nicht.
- Eine Einheit hat nur eine Waffe. Lenkflugkörper und Zweitkanonen fehlen noch.
- Das Gelände ist eben, Hindernisse blockieren keine Schüsse.
- Wracks sind nur Dekoration, man fährt hindurch.
- Fertige Pakete zum Weitergeben gibt es noch nicht. Beim Einrichten des Exports müssen die
  Dateien aus `game/data` ausdrücklich eingeschlossen werden, weil Godot `.ron` und `.txt` sonst
  auslässt.
