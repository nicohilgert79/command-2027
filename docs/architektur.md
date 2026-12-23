# Architektur

## Grundsatz

Simulation und Darstellung sind getrennt. Der Kern in `crates/sim` kennt weder Godot noch
Bildrate, Maus oder Uhrzeit. Er nimmt Befehle entgegen und rechnet 30 Ticks pro Sekunde.

```
Eingabe → Commander (GDScript) → RtsSimulation (Brücke) → World::step (Kern)
Anzeige ← VehicleView, Effects ← Lage, Ereignisse       ← Zustand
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
4. Türme richten und feuern
5. Geschosse bewegen, Treffer auswerten
6. Zerstörte Einheiten entfernen

## Vergleich mit dem Original

| Thema | Generals | Hier |
|---|---|---|
| Takt | 30 Hz | 30 Hz |
| Regeln | INI-Dateien | RON-Dateien, beim Laden geprüft |
| Zahlen | `float` | Festkomma |
| Trennung von der Anzeige | über Header durchlässig | eigenes Crate, vom Compiler erzwungen |
| Wegfindung | A* auf einem Raster mit Zonen | A* auf einem Raster, Zonen bei Bedarf |

## Bekannte Lücken

- Eine Einheit hat nur eine Waffe. Lenkflugkörper und Zweitkanonen fehlen noch.
- Das Gelände ist eben, Hindernisse blockieren keine Schüsse.
- Wracks sind nur Dekoration, man fährt hindurch.
- Der Gegner wehrt sich, greift aber nicht von selbst an.
- Fertige Pakete zum Weitergeben gibt es noch nicht. Beim Einrichten des Exports müssen die
  Dateien aus `game/data` ausdrücklich eingeschlossen werden, weil Godot `.ron` und `.txt` sonst
  auslässt.
