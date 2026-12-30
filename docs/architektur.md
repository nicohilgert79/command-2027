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

Im Mehrspielermodus werden wie beim Vorbild nur Befehle übertragen (Lockstep). Dafür muss
jeder Rechner exakt dasselbe Ergebnis liefern. Im Original hing das an einer Einstellung der
x86-Gleitkommaeinheit, die es auf Apple Silicon nicht gibt. Im Kern gelten deshalb diese Regeln:

- Festkommazahlen (`Fx`, 32 Bit vor und nach dem Komma) statt `f32` und `f64`,
- Winkel als ganze Zahl, Sinus und Arkustangens per CORDIC,
- kein `HashMap`, keine Uhrzeit, Zufall nur aus dem Zufallsgenerator der Partie,
- bei Gleichstand entscheidet immer die Kennung der Einheit.

Clippy setzt die ersten Regeln durch (`crates/sim/src/lib.rs`, `crates/sim/clippy.toml`).
`World::state_hash` bildet eine Prüfsumme über den gesamten Zustand. Die CI spielt auf Linux,
Windows und macOS dieselben Partien und vergleicht die Prüfsummen.

## Partien, Spielstände und Wiederholungen

`Game` (`crates/sim/src/game.rs`) hält eine Partie zusammen: die Aufstellung (`Setup` mit Szenario, Karte als Text und
Computerstufen), die Welt und alle Befehle seit dem Anfang. Daraus folgt der Rest:

- **Spielstand:** Aufstellung, Zustand der Welt und Befehle, mit `postcard` als Bytes. Eine Prüfsumme über die Spieldaten
  verhindert, dass jemand einen Stand mit anderen Werten weiterspielt, eine zweite prüft den Zustand nach dem Laden. Wer den
  Zustand oder das Verhalten der Simulation ändert, erhöht `FORMAT`.
- **Wiederholung:** dieselbe Aufstellung noch einmal, die Befehle kommen aus der Aufzeichnung statt von Spielern und Computern.
- **Sprung:** `Marks` merkt sich nebenher Zwischenstände, höchstens 24. Sind es so viele, fällt jeder zweite weg, und der
  Abstand verdoppelt sich. Eine Wiederholung beginnt am letzten Stand vor dem Ziel (`RtsSimulation.jump`) und rechnet den
  Rest ohne Bild nach (`catch_up`), je Bild 30 ms lang. Sie liegen nur im Speicher: Ein geladener Spielstand rechnet beim
  ersten Sprung von vorn.
- **Chronik:** `Chronicle` (`chronicle.rs`) schreibt alle fünf Sekunden Stärke und Summen jedes Spielers mit, dazu
  denkwürdige Augenblicke und Gefechte. Ein Gefecht sind Verluste, die zeitlich und räumlich zusammenliegen und mehr
  als einen Spieler treffen. Sie liest die Welt nur, eine Wiederholung schreibt deshalb dieselbe Chronik noch einmal.
- **Mehrspieler:** Auch über das Netz wandert nur diese Liste, je Tick ein `Turn` mit Befehlen und Wechseln zwischen
  Mensch und Computer.

In Godot legt `Saves` je Spielstand eine Datei mit einem Kopf (Name, Karte, Farben) und diesen Bytes ab.

## Spieler und Teams

`Teams` (`world/teams.rs`) kennt je Spieler die Menge seiner Verbündeten als Bitmaske, höchstens acht Spieler. Alles, was
Freund und Feind unterscheidet, fragt `are_allied` oder `are_foes`, niemand vergleicht Spielernummern. Sicht und
Gedächtnis (`Sight`) gehören dem Team, Vorräte und Entwicklung dem Spieler. `World::winner` nennt einen Lebenden des letzten
Teams. In Godot sagt `Sides`, wer verbündet ist und welche Farbe er hat.

## Partie-Regeln

`Terms` (`world/terms.rs`) steht im Szenario und gehört damit zu Spielstand und Wiederholung: Friedenszeit, Zeitlimit,
Siegbedingung, Kenntnis der Karte und Verbot von Schlägen. Die Vorgabe ergibt das übliche Gefecht.

- **Frieden:** `World::contacts` liefert keine Feinde, `apply` weist jeden Befehl mit einem Gegner als Ziel ab, Minen ruhen.
  Auch der Computer plant so lange keinen Angriff.
- **Zeitlimit:** Danach nennt `winner` das Team, das Gegner im höheren Wert zerstört hat, bei Gleichstand das mit dem
  größeren Besitz, sonst den Spieler mit der niedrigsten Nummer.
- **Kommandozentrale als Ziel:** Mit der letzten fertigen verschwindet alles andere, ohne dass jemand dafür Punkte bekommt.
- **Schläge verboten:** Stufen, die nichts als einen Schlag bringen, sind gesperrt und werden übersprungen.

Das Spieltempo steht nicht in der Simulation, `main.gd` rechnet nur mehr oder weniger Ticks je Sekunde.
`MatchRules` ist die Bedienung dazu, die Brücke übersetzt sie in `to_terms`.

## Mehrspieler

`crates/net` kennt weder Godot noch Grafik. Einer eröffnet die Runde, sein Rechner führt sie als `Host`: Er nimmt Befehle
an, ordnet sie einem Tick zu und schickt jedem denselben `Turn`. Alle, auch der Gastgeber selbst, sind `Client` und rechnen
die Partie aus diesen Zügen. Über die Leitung gehen darum nur wenige Bytes je Tick, egal wie groß die Schlacht ist.

- **`Host` ist eine Zustandsmaschine** ohne Uhr und ohne Netz: Nachrichten hinein, Nachrichten heraus, die Zeit kommt als
  Zahl. So lassen sich Ausfälle und langsame Rechner in Sekundenbruchteilen testen. `Server` gibt ihm Uhr und
  Verbindungen, ein lesender und ein schreibender Thread je Gast.
- **Takt:** Jeder hält einen kleinen Vorrat an Zügen. Er wächst, wenn die Leitung stockt, und schrumpft langsam wieder.
  `beat` spielt etwas schneller oder langsamer, statt zu springen. Liegt jemand 45 Ticks zurück, warten alle auf ihn.
- **Vertrauen:** Für wen ein Befehl gilt, bestimmt der Gastgeber anhand der Verbindung, nicht der Absender. Unzulässige
  Befehle bleiben in `World::apply` wirkungslos, zu große Nachrichten beenden die Verbindung.
- **Abweichung:** Alle 90 Ticks geht eine Prüfsumme an den Gastgeber. Wer abweicht, bekommt dessen Spielstand.
- **Ausfall:** Fehlt jemand, hält die Partie eine Minute an, danach setzt `Change::Computer` einen Vertreter ein. Mit dem
  Ausweis (`Key`) aus der Begrüßung bekommt er den Platz zurück, dazu den Spielstand und alle Züge seitdem.
- **Gleiche Version:** `build.rs` bildet eine Prüfsumme über den Quelltext von Simulation und Protokoll, dazu kommt eine über
  die Spieldaten. Nur wer in beidem übereinstimmt, darf herein.
- **Suche:** `beacon` fragt per UDP reihum in jedes Netz des Rechners, Gastgeber antworten.

Über das Internet erreichen sich zwei Rechner hinter Routern nicht direkt. `crates/relay` hält darum je Runde einen Raum
offen: Der Gastgeber meldet sich an, bekommt einen Code und holt für jeden Gast eine eigene Verbindung ab. Danach gehen
die Bytes unverändert durch, `Client` und `Host` merken keinen Unterschied. Der Server hängt von keiner anderen Kiste ab und
kennt das Spiel nicht, er muss also bei einer neuen Version nicht mit erneuert werden. Einrichtung und Grenzen stehen in
[server.md](server.md).

`RtsNetwork` (`crates/bridge/src/network.rs`) reicht das an GDScript weiter, `RtsSimulation::open_online` hängt die Partie
daran. In Godot führt `Online` die Runde und verbindet sich nach einem Abbruch von selbst neu. `Lobby` ist zugleich der
gemeinsame Raum: Die Seite des Gastgebers ist maßgeblich und verteilt ihren Zustand als JSON, ein Gast schickt nur Wünsche.
Alles, was so ankommt, geht durch `Online.clean_seats`. Speichern gibt es unterwegs nicht, die Aufzeichnung am Ende schon.
Die Teilnehmerliste kommt alle zwei Sekunden mit neuen Laufzeiten. `Lobby` baut ihre Zeilen darum nur neu auf, wenn sich etwas
geändert hat, und wartet damit, solange eine Auswahlliste offen ist.

Gegen Gegner, die ihr Spiel verändern, um die ganze Karte zu sehen, schützt dieses Verfahren nicht, denn jeder Rechner kennt
die ganze Partie. Das gilt für jedes Spiel dieser Bauart.

## Tasten und Einstellungen

`Keys` (`keys.gd`) kennt jede Aktion mit ihrer Vorgabe und den Lagen, in denen sie gilt (Einheiten, Pionier, Gebäude,
Bauplatzsuche). Zwei Aktionen dürfen dieselbe Taste haben, wenn sie nie zugleich gelten, sonst tauscht `assign` sie. Kein
anderes Skript nennt Tasten, alle fragen `Keys.shortcut` oder die `InputMap`. `Settings` speichert alles in einer Datei.
Ohne Fenster wird sie weder gelesen noch geschrieben, damit Tests die Einstellungen des Spielers nicht verändern.

## Ablauf eines Ticks

1. Befehle ausführen
2. Ziele wählen
3. Nächste Aufträge beginnen, fahren und fliegen, danach überlappende Einheiten auseinanderschieben
4. Bauen, reparieren und forschen, Nachschub laden, abliefern und abwerfen, Öl fördern, Fahrzeuge herstellen
5. Türme und bewaffnete Gebäude richten und feuern
6. Geschosse der Schläge starten und abfangen
7. Nebelwände verziehen und lenken Lenkwaffen ab, Geschosse bewegen, Treffer auswerten
8. Zerstörte Einheiten und Gebäude entfernen, Punkte vergeben
9. Instandsetzung
10. Sicht aller Spieler neu berechnen

Der Code dazu liegt in `crates/sim/src/world.rs` und den Modulen `movement`, `traffic`, `plans`, `combat`, `base`,
`supply`, `oil`, `airdrop`, `wings`, `works`, `berth`, `mines`, `decoy`, `smoke`, `develop`, `progress` und `sight`. Unzulässige Befehle bewirken nichts, denn im Mehrspielermodus kann ein Befehl eintreffen,
wenn das Gebäude schon zerstört oder der Nachschub schon ausgegeben ist.

## Fahren und Befehle

- **Vorausschauen** (`world/traffic.rs`): Jede Einheit am Boden probiert je Tick neun Richtungen und drei Geschwindigkeiten
  durch und schätzt, wie nahe sie dabei den anderen in den nächsten anderthalb Sekunden käme. Die billigste gewinnt. Zur einen
  Seite ausweichen kostet weniger als zur anderen, deshalb kommen Entgegenkommende aneinander vorbei. Welche Seite das ist,
  wechselt von Achtel zu Achtel der Karte (`Map::is_mirrored`), sonst wären gespiegelte Startplätze nicht gleich viel wert. Ein
  Fahrzeug zählt dabei als zwei Kreise hintereinander, ein Trupp als einer. Je länger jemand schon steht, desto enger fährt er
  vorbei.
- **Engstellen:** Ist die Fahrbahn für zwei zu schmal, lässt der weiter Entfernte den anderen zuerst durch, höchstens
  eine Sekunde lang.
- **Nachrücken:** Beim Angriffsmarsch fahren Schützen bis auf 80 % ihrer Reichweite an ihr Ziel heran. Bliebe die
  erste Reihe am Rand der Reichweite stehen, käme die zweite nicht zum Schuss. Das gilt nicht für Haubitzen.
- **Platz machen:** Wer untätig im Weg steht, fährt auf Bitte zur Seite und danach zurück. Wer seine Position hält
  oder schießt, bleibt stehen, die anderen fahren um ihn herum.
  Ein neuer Auftrag beendet das, sonst führe er danach erst zur alten Stelle. Auf den letzten 20 Metern vor dem eigenen
  Platz bittet niemand mehr, solange er noch vorankommt.
- **Plätze einer Gruppe:** `rear_first` vergibt die hintersten zuerst, gesehen von dort, wo der Weg am Ende herkommt. Bekäme
  der Vorderste die Mitte, müsste er für die Nachkommenden noch einmal weg.
- **Rückwärtsgang:** Räder wenden nicht auf der Stelle. Liegt das Ziel hinter ihnen oder innerhalb ihres Wendekreises,
  setzen sie zurück. Panzer tun das nur auf kurzen Strecken.
- **Notbehelf:** Wer zu lange auf der Stelle tritt (`Helm::watch_progress`), setzt erst ein Stück zurück und sucht sich
  dann einen neuen Weg. Drei Sekunden lang darf er sich dabei an eigenen Fahrzeugen vorbeischieben, sonst
  blockieren sich Kolonnen für immer. `separate` trennt nur noch, was sich trotz allem überlappt.
- **Aufträge** (`world/plans.rs`): Neben dem laufenden `Order` hat jede Einheit einen `Plan` mit weiteren. Wegpunkte,
  Streifen und die Rückkehr zum Posten sind Einträge darin. Ein neuer Befehl löscht den Plan (`Command::replaces_plans_of`).
- **Dauerbefehle** (`Habits`) gelten über Aufträge hinweg: Auto-Reparatur, Position halten, Feuer einstellen.
  Untätige eilen Nachbarn zu Hilfe, die beschossen werden, und kehren danach auf ihren Posten zurück, außer sie
  halten ihre Position.

## Basisbau und Wirtschaft

- **Bauplatz:** Zwischen Gebäuden genügt eine freie Zelle. Erreichbar bleibt trotzdem alles: Vor jedem Tor,
  rund um Nachschubzentren und Lager bleiben drei Zellen frei, also eine Fahrspur, und kein Neubau darf
  Zellen voneinander trennen, zwischen denen man vorher fahren konnte (`world/site.rs`). `World::placement`
  prüft den Platz und nennt den Grund, `nearest_site` rückt ihn um höchstens vier Zellen zurecht. Der
  Computer baut mit einer ganzen Fahrspur Abstand, solange er solche Plätze findet.
- **Drehung:** Ein Gebäude steht in einer von vier Richtungen (`Facing`). Die Karte merkt sich je belegter Zelle,
  wohin das Tor zeigt, damit Wege aus einem Gebäude immer dort beginnen.
- **Tor:** Fahrzeuge verlassen ein Gebäude immer durch das Tor, passend zum Modell. Wer in einem Gebäude
  steht, fährt zuerst hinaus, auch nach einem Haltbefehl oder während eines Angriffsmarsches.
- **Strom:** Kraftwerke erzeugen, andere Gebäude verbrauchen (`power` in `structures.ron`). Bei Mangel
  läuft die Fertigung nur in dem Anteil der Ticks, für den der Strom reicht, mindestens in jedem dritten.
- **Nachschub:** Eine Kiste ist 75 wert, ein Transporter lädt vier. Rund um Lager und Zentrum sucht
  sich jeder einen eigenen Halteplatz. Ein Nachschubzentrum muss mindestens sieben Zellen vom Lager
  entfernt stehen, sonst könnten Transporter ohne Fahrt laden und abliefern.
- **Öl:** Ein Ölfeld (`o` auf der Karte) bleibt frei, nur ein Förderturm passt darauf und rastet dort ein. Er zahlt in
  Schritten von 100 aus.
- **Pipeline:** `World::plan_pipeline` sucht den Weg zum nächsten Nachschubzentrum und zerlegt ihn in Stücke von
  höchstens zwölf Metern. Jedes Stück ist ein kleines Gebäude, damit Bauen, Beschuss, Reparatur und Sicht ohne
  Sonderregeln gehen, es belegt aber keine Zellen: Fahrzeuge fahren darüber. Sie wirkt nur vollständig. Von selbst
  schießen Einheiten erst darauf, wenn sonst nichts zu tun ist.
- **Versorgungsflüge:** Eine Abwurfzone ruft in festem Takt ein Transportflugzeug (`Role::CargoPlane`). Es kommt vom
  Kartenrand, hört auf keine Befehle und zahlt erst aus, wenn die Kisten gelandet sind. Wer es vorher abschießt,
  bekommt dafür Punkte.
- **Instandsetzung:** `care` macht ein Gebäude zur Werkstatt oder zum Lazarett (`world/care.rs`). Es zählt die beste
  Quelle in Reichweite, mehrere Werkstätten nebeneinander helfen also nicht. Einmal in der Sekunde heilt sie einen festen Anteil
  der Trefferpunkte. Trupps verlieren und gewinnen damit Soldaten, `SquadView` lässt sie vom Lazarett herbeilaufen.
  Was eine Werkstatt gerade tut, erschließt `WorldView._mend` aus dem steigenden Zustand der Fahrzeuge und schickt ihnen
  `Mechanics` entgegen. Die Monteure sind Zierde.
- **Ausbauten:** `annexes` nennt, was sich an einem fertigen Gebäude dazukaufen lässt (`world/annex.rs`,
  `Command::Extend`). Jedes hat Platz für einen, der ohne Pionier wächst. Was er bringt, steht in den Daten: `power`,
  `care` oder eines der Felder von `Perks`. Ein Fließband lässt die ersten beiden Aufträge der Warteschlange zugleich
  laufen, Panzerung (`Unit::plating`) und Rang gibt das Gebäude jeder neuen Einheit mit. Notstrom hält alles in Gang, was
  sonst bei Mangel ganz ruht, die Fertigung bleibt langsam. Ein zweiter Block wächst auch bei Strommangel weiter.
- **Bauform** (`Form`): Alles, was entsteht, ist ein `Structure`. Nur `Building` zählt als Gebäude, etwa für Sieg und
  Bilanz. Pipelines, Gräben und Minenfelder liegen flach und belegen keine Zellen.
- **Zivile Gebäude** (`world/landmark.rs`, Zahlen in `landmarks.ron`) sind keine `Structure`, sondern eine eigene Liste:
  Sie zählen nicht für den Sieg und stehen von Anfang an auf der Karte. Besetzt wird mit
  einem Zähler, der nur läuft, solange allein Trupps einer Seite im Umkreis stehen. Lieferungen folgen einem Takt, der
  für alle gleich läuft, ein Wechsel des Besitzers setzt ihn nicht zurück. Den Besitzer zeigt die Sicht so, wie man ihn
  zuletzt gesehen hat. Wer ein Gebäude verliert, erfährt es immer.
- **Ruinen** (`world/ruin.rs`): Zivile Gebäude mit `hit_points` nehmen Schaden wie Häuser, also durch Flächenwirkung und durch
  Schüsse, die sonst nichts treffen, das eigene Feuer verschont eigene und verbündete. Ohne `hit_points` ist eines unzerstörbar.
  Als Ziel eines Angriffsbefehls gilt nur, was nach Wissen des Spielers ein Gegner hält (`Sight::held_landmark`), und von selbst
  zielt niemand darauf (`Contact::is_civil`). Wechselt der Besitzer, endet der Angriff von allein. Bei null entsteht ein `Ruin`: Die
  Zellen bleiben gesperrt, damit sich kein Weg ändert, nur Schüsse gehen darüber hinweg. Der Wiederaufbau wird einmal bezahlt,
  danach darf jeder Pionier daran arbeiten. `fire` in den Daten lässt die Ruine brennen (`World::burn`), das trifft alle, auch Gebäude.
- **Kein Strom, keine Flugabwehr:** Bewaffnete Gebäude mit Strombedarf schießen bei Mangel nicht.

## Stellungskampf

- **Linien** (`world/works.rs`): `World::plan_line` zerlegt eine gezogene Linie in Stücke, die den Zellen folgen, und
  nennt für jedes, ob es passt. Der Befehl trägt nur Anfang und Ende, die Brücke zeigt denselben Plan als Vorschau.
- **Gräben** sind auf der Karte eine Eigenschaft der Zelle und beim Boden eine eigene Art (`Terrain::Trench`), damit
  gelten Schutz und Tarnung wie überall aus `terrain.ron`. Die Wegsuche hält Trupps darin, wenn der Umweg klein ist.
  Fahrzeuge fahren darüber hinweg, Gebäude schütten sie zu.
- **Panzersperren** sperren Zellen nur für Fahrzeuge (`Gait`). Dieselbe Prüfung wie bei Gebäuden verhindert, dass
  sie Teile der Karte voneinander trennen.
- **Besatzungen** (`world/berth.rs`): Ein Trupp an Bord bleibt eine Einheit mit einem `Berth`, nimmt aber an nichts
  teil. Aus einem Bunker schießt er, aus einem Schützenpanzer nicht. Fremde Besatzungen verrät die Sicht nicht.
  `Unload` setzt alle ab, `Alight` nur einen. Die Brücke nennt in `crews` nur Besatzungen, die der Betrachter kennt, daraus zeichnet `Commander` die
  Felder über dem Haus.
- **Rodung** (`world/timber.rs`): Jede Baustelle zählt in `trees` die Waldfelder unter ihrer Grundfläche. Solange dort noch
  welche stehen, zählt die Arbeit der Pioniere aufs Fällen und nicht auf `built`. Alle `FELLING` Ticks wird die Zelle, die dem
  Pionier am nächsten liegt, zu offenem Boden. Tarnung, Deckung und Tempo folgen daraus von selbst. Eine Schneise
  (`Form::Clearing`) ist eine Linie wie ein Graben, die nach dem Fällen verschwindet, ebenso, wenn ihr Spieler keinen Pionier
  mehr auf irgendeiner Baustelle hat. Der Computer nimmt Plätze im Wald nur, wenn `sites_around` keinen anderen findet.
- **Gerodetes im Nebel:** `Sight::unnoticed` merkt sich je Seite, was sie noch nicht gesehen hat. Dort nennt `View::terrain_at` weiter
  Wald, und im Bild stehen die Bäume, bis jemand hinsieht. Die Brücke liefert mit `clearings` nur, was der Betrachter weiß.
- **Graben und Bunker:** Ein Graben, der an einem Bunker beginnt, gehört zu dessen Eingang: Trupps gehen durch ihn hinein
  und kommen darin wieder heraus. Im Bild reicht er unter die Anschüttung (`WorkView.links_to`, `FieldWorks.passage`).
- **Häuser** (`world/house.rs`): `Map::build_houses` teilt Ortschaften in Grundstücke und sperrt deren Zellen je nach
  `Gait`: Räder kommen nirgends durch, Ketten nur durch dünne Mauern (`Wall::Thin`), und das mit einem Zuschlag bei der
  Wegsuche (`Costs::BREAKING`). Jeder Einschlag beschädigt die Häuser ringsum. Als Träger einer Besatzung gelten für sie
  dieselben Regeln wie für Bunker. `Sight` merkt sich je Spieler, wie er jedes Haus zuletzt gesehen hat.
- **Schusslinien** (`bulk.rs`): `Bulk` ist ein Raster aller hohen Hindernisse. Häuser füllen es über `Map::set_walls`, Gebäude
  nach ihrem Muster `bulk`, sobald sie fertig sind, Felsen dort, wo mindestens zwei Seiten an weiteren Fels grenzen. Nur dort
  liegen auch im Bild hohe Brocken. Ein Meter am Rand bleibt frei. `Bulk::obstacle` verfolgt die Linie durch das Raster. Das
  Hindernis, in dem sie beginnt oder endet, zählt nicht: So schießt man aus Häusern heraus und auf Gebäude. Die Waffen fragen
  danach bei der Zielwahl und vor jedem Schuss (`Shooter::has_line_to`), das Geschoss in jedem Tick (`World::wall_ahead`). Wer
  angreift, fährt weiter, bis links und rechts der Linie etwas Platz ist (`Unit::close_in`). Es gilt nur für flache
  Flugbahnen vom Boden zum Boden (`WeaponType::flies_flat`). `World::fire_field` zeichnet das Schussfeld für die Anzeige und
  lässt dabei aus, was der Spieler noch nicht entdeckt hat. Die Muster sind an den Modellen gemessen: Hoch ist eine Zelle, die auf
  1,7 m Höhe etwa zur Hälfte gefüllt ist, denn so hoch fliegen die Geschosse.
- **Minen** (`world/mines.rs`) lösen nur fremde, fahrende Bodenfahrzeuge aus. Wer ein Feld kennt, umfährt es, wenn
  der Umweg nicht zu groß ist (`Costs::avoiding`). Welche Mine eine Nation legt, steht bei `minefield` in
  `structures.ron`, mit Beleg.
- **Attrappen** (`world/decoy.rs`) entstehen als flaches Bauwerk (`Form::Decoy`). Ist es fertig, ersetzt es eine Einheit
  mit dem Merkmal `Unit::decoy`: Sie nimmt keine Befehle an, sieht nichts, zählt nirgends mit und fällt beim ersten
  Treffer. Jeder Gegner hält sie für echt, bis er sie aus der Nähe sieht (`Decoy::known_to`). Danach schießt er nicht mehr
  von selbst darauf. Die Brücke verrät eine Attrappe nur dem, der sie durchschaut hat.
- **Nebelwand** (`world/smoke.rs`): `Command::Smoke` stellt je Fahrzeug eine Wolke auf. Wer darin steht (`Unit::smoked`),
  ist nur im Umkreis von 28 m zu sehen und sieht und zielt selbst nicht weiter. Jede Lenkwaffe prüft einmal, ob sie ihr
  Ziel im Nebel verliert. Haubitzen schießen auch aus dem Nebel, sie zielen nach Karte.
- **Im Bild:** `TrenchNet` kennt alle Gräben und stellt die Soldaten darin hintereinander auf. `Terrain` führt zwei
  Höhenkarten, mit und ohne Gräben. `FieldWorks` baut die Modelle: Wo ein Graben in den nächsten mündet, bleibt die
  Wand offen, deshalb bekommen auch seine Nachbarn ein neues.

## Aufklärung mit Gerät

`world/recon.rs` behandelt alles, was mehr ist als ein Sichtkreis. Die Fähigkeiten stehen als Zahlen bei der Einheit,
nicht bei der Rolle: `drone_sight_m`, `lies_low`, `radar_m` und `jamming_m`.

- **Aufbauen:** Wer steht, richtet sich zwei Sekunden lang ein (`Unit::is_set_up`). Erst dann steigt die Drohne des
  Trupps, tarnt sich der Spähwagen, arbeiten Radar und Störsender. Wer weggeschoben wird, beginnt von vorne.
- **Radar:** Schießt eine Haubitze in seinem Umkreis, kennt sein Besitzer acht Sekunden lang ihren Ort (`Trace`). Fährt
  sie acht Meter weiter, ist die Spur kalt.
- **Störsender** nehmen fremden Drohnen im Umkreis die Sicht, fliegenden wie denen der Trupps. Schläge mit `is_drone`
  verlieren dort ihr Ziel und gehen 14 bis 30 m daneben. Wer sendet, ist überall zu sehen.
- **Angriffsdrohnen** (`world/pilots.rs`): `drones` in `units.ron` sagt, wie viele ein Trupp mitführt und wie lange er an der
  nächsten baut, seine Waffe ist eine davon. Solange ein Geschoss mit `is_piloted` von ihm fliegt, überspringt
  `follow_orders` den Trupp. Fehlt der Schütze oder stört ein Störsender, verliert es die Lenkung (`lose_control`). Die
  Kamera deckt unterwegs den Boden auf. `RtsSimulation.projectiles` nennt den Trupp, damit `Effects.feeds` seine Drohne
  verfolgen und `DronePicture` ihr Bild zeigen kann.
- **Im Bild:** `ReconFactory` baut Fahrzeuge und Drohnen. Mast oder Antenne sind ein eigenes Teil (`rig`), das
  `VehicleView` im Stand ausfährt. Die Drohne eines Trupps (`TeamDrone`) ist nur Darstellung.

## Flugzeuge

`world/wings.rs` führt alles, was von einem Fliegerhorst startet. Ob ein Typ dazugehört, sagt `sortie` in `units.ron`:
Schuss je Einsatz, Zeit in der Luft, Zeit zum Beladen.

- **Bahnen:** Der Horst hat vier Stellplätze (`STANDS`) und je einen eigenen Lande- und Startweg: von hinten über
  den Zaun, nach vorne zum Tor hinaus. So warten Flugzeuge nie aufeinander, und kein Gebäude steht im Weg.
- **Phasen** (`Stage`): geparkt, im Start, in der Luft, in der Landung. Geparkte sind Ziele am Boden, für die Flugabwehr
  gibt es sie dann nicht. Beladen und ausgebessert wird nur mit Strom.
- **Anflug:** Flugzeuge können nicht stehen bleiben und nicht beliebig eng wenden. Liegt ein Ziel im Wendekreis,
  gewinnen sie erst Abstand (`Wing.extends`) und drehen dann ein. Ohne dieses Gedächtnis kreisten sie ewig um den Punkt.
- **Waffen** zeigen in Flugrichtung, nur ihr Suchkopf schwenkt. Bomben (`Flight::Falling`, Schadensart `Bomb`) treffen
  den Ort, an dem das Ziel beim Abwurf war.
- **Aufträge:** Angriff, Kreisen und Streife enden, wenn Munition oder Treibstoff knapp werden, die Streife geht nach
  dem Beladen weiter. Ein Gebäude, das noch steht, kommt wieder an die erste Stelle des Plans (`come_back_for`), so
  fliegen sie es an, bis es fällt. Der Computer ruft seine nach jedem Einsatz zurück und wägt neu ab. Wer seinen
  Horst verliert, sucht einen freien Platz auf einem anderen und stürzt sonst ab.
- **Im Bild:** `JetFactory` baut die zehn Flugzeuge aus Maßen in echten Metern, `JetView` rechnet Höhe, Kurvenlage,
  Fahrwerk und Nachbrenner aus der Bewegung am Boden. `BuildingParts.flight_line` legt die Bahnen aller Horste an.
- **Steigen und Sinken:** Die Simulation nennt nur den Anteil der Flughöhe. `AircraftView.climb` folgt ihm mit begrenzter
  Geschwindigkeit, auch wenn er springt, weil ein Flugzeug durchstartet oder seinen Horst verliert.
- **Landeplätze** (`world/pads.rs`): Hubschrauber und größere Drohnen (`UnitType::needs_pad`) haben statt eines `Wing` nur ein
  `Hover`: ihre Höhe in Ticks und den Platz, der ihnen gehört. Solange sie nicht ganz oben sind, führt sie `use_pads`,
  nicht die Wegsuche. Hubschrauber sinken senkrecht, Drohnen kommen von vorne herein und starten durch, wenn sie den Platz
  verfehlen. `assign_pads` verteilt die Plätze nach Entfernung und schickt eine fertige Maschine weg, wenn andere warten.
  Die Orte stehen zweimal: `PADS` im Kern und in `BuildingParts`.
- **Nase zum Ziel:** Die Waffen eines Hubschraubers hängen fest am Rumpf. Schwebt er, dreht ihn `Unit::brake` deshalb zu dem,
  was er beschießt. Solange er fliegt oder erst zum Weg schwenkt, gehört die Nase der Lenkung, sonst hingen beide aneinander fest.
- **Wer am Boden steht**, ist ein Bodenziel (`World::is_aloft`), das gilt für Flugzeuge wie Hubschrauber. Mit dem Flugplatz geht
  er verloren, außer ein Hangar (`Perks::cover`) schützt ihn. `Perks::service` verkürzt Beladen und Instandsetzung.
- **Täuschkörper** (`world/flares.rs`): Die Forschung legt fest, welche Rolle wie viele Salven hat. `lure_missiles` sieht nach
  Raketen, die in weniger als 24 Ticks treffen, und stößt eine Salve aus. Sie brennt 40 Ticks. Jede Rakete, die ihr
  begegnet, wird einmal ausgelost: `lure` in `weapons.ron` nennt die Wahrscheinlichkeit, mit der sie danebengeht. Infrarotsucher
  fallen am häufigsten darauf herein, funkgelenkte Raketen am seltensten.

## Waffen

Eine Waffe (`weapons.ron`) hat eine Schadensart, eine Flugbahn und zulässige Ziele.

- **Direkt:** Panzer- und Maschinenkanonen, Gewehre. Das Geschoss fliegt dorthin, wo das Ziel voraussichtlich
  sein wird, und kann vorbeigehen.
- **Gelenkt:** Panzerabwehr- und Flugabwehrraketen folgen ihrem Ziel.
- **Ballistisch:** Haubitzen schießen auf einen Punkt, mit Mindestreichweite und Wirkung in der Fläche. Ihre
  Reichweite ist größer als ihre Sicht, sie brauchen also jemanden, der das Ziel sieht. Dafür gibt es Drohnen.
- **Fallend:** Bomben und Gleitbomben der Jagdbomber, mit großer Wirkung in der Fläche.

`damage.ron` sagt, wie viel eine Schadensart gegen welche Panzerung ausrichtet. Daraus ergibt sich der Kreislauf:
Panzer schlagen Schützenpanzer und Schützen, Panzerabwehrtrupps und Hubschrauber schlagen Panzer, Schützen
schlagen Panzerabwehrtrupps, Flugabwehr schlägt Hubschrauber und ist am Boden wehrlos.

Fluggeräte kennen keine Hindernisse und kollidieren nur untereinander. Ihre Höhe gibt es nur in der Anzeige.

## Vor- und Nachteile des Geländes

- **Werte** stehen in `terrain.ron`. Beim Laden trägt `ground::load` bei jedem Einheitentyp ein, was jede Art von
  Boden für ihn bedeutet (`Footing`), Fluggeräte bekommen überall den neutralen Wert.
- **Tempo** bestimmt auch die Wegfindung: `Costs` macht langsamen Boden teurer. Beim Begradigen bleibt ein Weg
  auf der Straße, solange die Abkürzung mehr als 3 % kosten würde.
- **Schutz** hängt davon ab, woher ein Treffer kommt (`Threat`): aus der Luft, von Artillerie oder direkt. Fahrzeuge
  sind im Wald vor direktem Feuer nicht besser geschützt, sonst hielten Panzer dort mehr Treffer aus.
- **Tarnung:** `Sight` merkt sich neben den einsehbaren Zellen die, die jemand aus höchstens sieben Zellen
  sieht. Getarnte Einheiten sind nur dort zu sehen. Ein Schuss verrät sie drei Sekunden lang.
- **Sicht und Reichweite** kommen als Zuschlag zu denen aus der Entwicklung (`bonus_of`).

## Entwicklung und Schläge

- **Punkte** bekommt, wer zuletzt getroffen hat: einen je 100 Nachschub, die das Zerstörte gekostet hat. Dafür merkt
  sich jede Einheit und jedes Gebäude die letzte Verwundung (`Wound`).
- **Wege** stehen in `upgrades.ron`, ihre Stufen folgen aufeinander. Ab der zweiten Stufe verschließt ein Weg die unter
  `closes` genannten und braucht das Forschungszentrum. `World::barrier` prüft einen Kauf und nennt den Grund einer
  Ablehnung.
- **Erfahrung** sammelt die Einheit, die zuletzt getroffen hat, in Höhe des Preises. `ranks.ron` nennt die Schwellen in
  Prozent ihres eigenen Preises, sonst stiegen billige Einheiten kaum auf. Schläge und Gebäude sammeln keine.
- **Bilanz:** `Record` zählt je Spieler für die Auswertung mit: Gebautes und Verlorenes je Typ (`Thing`) und wer womit was
  zerstört hat (`Duel`). Dafür trägt jede Wunde (`Wound::by`), womit sie geschlagen wurde. Jeder Nachschub läuft durch das
  Kassenbuch (`Ledger`, `world/ledger.rs`): `earn` und `spend` buchen nach Herkunft und Zweck, `refund` nimmt eine Ausgabe
  zurück. Start plus Einnahmen minus Ausgaben ergibt deshalb immer den Bestand.
- **Stufen** geben Einheiten frei (`unlocks`), verbessern Rollen um Prozentwerte (`boosts`) oder erlauben einen Schlag
  (`strike`). Zuschläge stehen fertig zusammengerechnet in `Player::bonuses`.
- **Schläge** sind Waffen ohne Schützen. Ihre Geschosse starten 70 m hinter der eigenen Basis. Jede Flugabwehr, an der
  sie vorbeikommen, hat je Schuss eine Chance von `interception` Prozent. Ziele müssen erkundet sein.

Die Stufen kosten 60, 130 und 220 Punkte. Zwischen Computern kommen nach fünf Minuten im Mittel 140 Punkte zusammen,
nach zehn 390. Eine gewöhnliche Partie reicht also für etwa einen ganzen Weg.

**Forschung** (`projects.ron`, `world/develop.rs`) kostet Nachschub statt Punkte und läuft als `Structure::study` neben der
Produktion, je Gebäude eine. Ihre Zuschläge landen in derselben Summe `Player::bonuses` wie die der Stufen, getarnte Rollen
in `Player::veiled`. Bei Strommangel geht sie so langsam voran wie die Fertigung. Die Wirkung ist für alle Nationen gleich,
das Gerät mit Beleg steht je Nation unter `gear`. Ohne Beleg gibt es die Forschung für diese Nation nicht.

Jede Nation hat drei Wege: zwei, die einander ausschließen, und einen freien. Ein Test achtet darauf. Der
Computergegner erwartet sie in der Reihenfolge Panzer, Drohnen, Fernwaffen. Bilder von Stufen, die nur
Zuschläge geben, stehen in `Portraits.EXHIBITS`, sonst zeigt die Karte die erste verbesserte Einheit.

## Nebel des Krieges

Der Kern führt für jeden Spieler Buch, welche Zellen er gerade einsieht, welche er schon einmal gesehen
hat und woran er sich erinnert (`crates/sim/src/world/sight.rs`). Die Sichtweiten stehen als `sight_m`
bei den Einheiten und Gebäuden.

- **Fahrzeuge** des Gegners sind nur zu sehen, solange sie in Sichtweite sind. Wer ein Ziel aus den Augen
  verliert, fährt als Angriffsmarsch dorthin, wohin er zuletzt unterwegs war.
- **Gebäude und Lager** bleiben im Gedächtnis, wie sie zuletzt aussahen. Dass eines nicht mehr steht,
  zeigt sich erst, wenn wieder jemand hinsieht. Auch Transporter merken erst vor Ort, dass ein Lager
  leer ist.
- **Bauen** geht nur auf erkundetem Boden. Steht dort unbemerkt etwas im Weg, verrät die Vorschau das
  nicht: Der Pionier fährt hin, und erst dann ist es zu sehen.
- **Sichtweite über Schussweite:** Jede Einheit muss mindestens acht Meter weiter sehen als schießen, sonst
  lädt das Spiel die Daten nicht. Gebäude sehen jeden, der auf sie schießen kann, das prüft ein Test.
- **Ohne Gebäude kein Versteck:** Wer kein Gebäude mehr hat, wird überall gesehen. Sonst müsste man am
  Ende einer Partie einzelne Fahrzeuge suchen.

`World::view` liefert die Welt, wie ein Spieler sie kennt. Computergegner und Brücke benutzen für
Einheiten, Gebäude und Lager nur diese Sicht, dadurch kann keiner von beiden etwas ausnutzen oder
verraten. Ein Test lässt den Gegner im Verborgenen umherfahren und prüft, dass der Computer Tick für
Tick dieselben Befehle gibt.

Für die Anzeige liefert die Brücke eine Helligkeit je Zelle, `fog.gdshader` dunkelt damit das fertige
Bild ab. Nach dem Ende einer Partie zeigt das Spiel die ganze Karte.

## Darstellung

- **Gelände:** `Battlefield` baut die Landschaft aus derselben Textkarte wie der Kern. Der rechnet eben, das
  Relief gibt es nur im Bild: `Terrain` berechnet Höhen, `terrain.gdshaderinc` verteilt daraus und aus
  Rauschen sieben fotografierte Bodenschichten, dazu in der Steppe Äcker und Getreide. Fahrzeuge neigen sich mit dem Hang, unter Gebäuden wird der
  Boden eingeebnet.
- **Kartenrand:** Straßen, die ihn queren, laufen draußen in einem Tal weiter (`Battlefield.exits`), Wald und Fels verlieren sich.
  `Backdrop` stellt Windräder, Kühltürme, Schornsteine und Hochhäuser dorthin und blendet aus, was zwischen Kamera und Spielfeld geriete.
- **Hafen:** Wo ein Parkplatz (`P`) an Wasser grenzt, baut `Harbour` einen Kai, je nach Platz mit Kränen, Frachtern oder Kuttern, an
  der Küste dazu Tonnen und einen Leuchtturm. Für die Regeln bleibt das Wasser, deshalb steht alles dort, wo niemand hinkommt.
- **Modelle** entstehen im Code (`MeshKit` und die Klassen mit der Endung `Factory`, dazu `Flora`). Für beide
  Fraktionen einer Partie werden sie vor dem Start gebaut. `MeshKit` schreibt in
  die Eckenfarbe, wo Kanten und wo der Boden sind. Damit zeichnet `paint.gdshader` Abrieb, Schlamm, Tarnmuster
  und bei Schäden Ruß. Alle anderen Oberflächen trägt `surface.gdshader` von drei Seiten auf, deshalb braucht
  kein Körper Texturkoordinaten.
- **Gebäude der Nationen:** Kommandozentrale, Kaserne, Fahrzeugwerk, Heeresflugplatz, Fliegerhorst und Kraftwerk baut jede Fraktion auf
  ihre Art (`american_buildings.gd` und so weiter). Die übrigen teilen sich ein Modell (`StructureFactory`,
  `ServiceBuildings`) und bekommen Farben, Mauern und Dächer der Nation. Gemeinsame Bauteile stehen in `BuildingParts`.
  Grundfläche, Tor, Landeplätze und der Platz für das Lazarett sind überall gleich, das prüft der Testteil `nations`.
- **Ausbauten:** `AnnexFactory` baut alle zehn Modelle und kennt die freien Stellen auf den Dächern jeder Nation.
- **Bewegung an Gebäuden:** `BuildingSite` sammelt beim Bauen das Modell, die Schornsteine, die Schweißplätze und alles,
  was sich dreht, schwenkt oder fährt. Jedes dieser Teile nennt seine Bedingung: `built` läuft immer, `powered` nur mit
  Strom, `busy` nur während einer Fertigung. `StructureView` bewegt sie. Bei Strommangel gehen beim Spieler die Lichter
  aus, beim Gegner nicht, denn das verriete seine Lage.
- **Schäden an Gebäuden:** `StructureView` merkt sich, wo es einschlägt, und lässt `Breakage` dort je zehn Prozent Schaden ein Loch reißen.
  `damage.gdshaderinc` schneidet es aus den Mauern, dahinter sieht man ins Innere, weil `building.gdshader` auch die
  Rückseiten zeichnet. Masten und Kamine (`MeshKit.firm`) werden nur schwarz, sonst schwebte ihr oberer Teil. Ab 62 % raucht es, ab 36 % brennt es, Reparaturen schließen alles wieder. Zerstörte Gebäude
  stürzen von oben her ein und bleiben als Ruine liegen, bis dort neu gebaut wird. Für die Regeln ist der Platz frei,
  Fahrzeuge brechen durch die Reste.
- **Trupps:** Die Simulation kennt nur die Mitte eines Trupps. `SquadView` lässt jeden Soldaten an seinen Platz
  laufen und zeigt so viele, wie der Trupp noch Kraft hat. Auf dem Marsch gehen sie in zwei Reihen und tragen die Waffe
  gesenkt, im Gefecht legen sie an, knien oder legen sich hin, laden nach und suchen über `Cover` Schutz hinter Bäumen,
  Felsen, Kleinkram und Hausecken. Der Führer gibt Handzeichen. Das alles gibt es nur im Bild, für die Regeln steht der
  Trupp an einem Ort. Ändert sich bei einem Trupp nichts, rechnet er auch nichts.
- **Soldaten:** `SoldierFactory` baut alle Soldaten eines Trupps als ein Modell. Jedes Teil trägt ein Bit je Platz, der
  Shader blendet aus, was ein Soldat nicht hat. So sieht jeder anders aus, und der Trupp braucht nur einen
  Zeichenaufruf. `soldier.gdshader` enthält das Skelett: Schrittkurven, Ellbogen und Knie, Griff an der Waffe. Vier Werte
  je Soldat steuern es. Wer fällt, kippt vom Einschlag weg (`Event::Impact` nennt die Flugrichtung) und
  bleibt in einer von fünf Haltungen liegen, die ebenfalls der Shader stellt, seine Waffe neben ihm. Blut gibt es nicht.
- **Bewegliche Teile an Fahrzeugen:** Rohr, Räumschild und Baggerarm sind eigene Meshes. Beim Schuss läuft nur das Rohr
  zurück, die Wanne nickt. Pioniere arbeiten mit Schild und Arm, solange `RtsSimulation.workplaces` sie an einer Baustelle nennt.
- **Schläge:** `MissileFactory` baut ihre Geschosse und legt fest, ob sie flach, steil oder dicht über dem Boden
  anfliegen. Der Kern kennt nur ihren Ort auf der Karte.
- **Fluggeräte:** Höhe, Fluglage und das Kreisen der Drohnen rechnet allein `AircraftView`, für die
  Transportflugzeuge `TransportView`. Auch die Kisten am Fallschirm (`SupplyDrop`) gibt es nur im Bild.
- **Über die Dächer:** Für die Regeln fliegen Drohnen, Marschflugkörper und Hubschrauber über Häuser hinweg, eine Höhe
  kennen sie nicht. `Skyline` weiß, was wie hoch ist, und liefert für jede Stelle die nötige Höhe. Sie hängt nur vom Ort
  ab, nicht vom Bild davor, darum springt nichts. Das Haus, auf das ein Geschoss zielt, zählt nicht mit.
- **Effekte:** `Effects` übersetzt Ereignisse und Fahrverhalten in Teilchen. Jede Teilchenart ist ein `Swarm`, ein
  Ringpuffer in einem Zeichenaufruf. Der Shader rechnet Bewegung und Verblassen aus dem Startzustand, deshalb
  kosten auch Tausende kaum Rechenzeit. Feuerbälle, Rauch, Staub und Flammen sind Bildfolgen aus einer eigenen
  Gassimulation (`art/fluid`). Spuren, Brandflecken und Trichter liegen als Flächen auf dem Relief und drücken das
  Gras nieder.
- **Landschaften** stehen in `Landscapes.LOOKS`: Bodenschichten, Bewuchs, Felsen, Wasser, Licht, Wetter und Farbe
  des Schmutzes. Eine Karte wählt ihre mit der Kopfzeile `!landscape`. Fahrzeuge und Soldaten bekommen über globale
  Shaderwerte den passenden Anstrich, auf Dächern liegt Sand oder Schnee.
- **Bewuchs:** `Flora` baut 21 Arten, `Landscapes.LOOKS` verteilt sie: Wälder, Unterholz, Ufer, Streuwuchs, Alleen
  und Sonnenblumenfelder. Außerhalb der Wälder steht nur Vereinzeltes, damit nichts nach Deckung aussieht, was
  keine ist. Startplätze, Lager und Ölfelder bleiben frei. `Forest` kennt jedes Gewächs auf der Karte: Fahrzeuge
  walzen es nieder, Explosionen knicken es um, Pioniere fällen es und lassen Stümpfe zurück, und über Einheiten wird das Laub
  durchsichtig. Für die Regeln zählt nur die Zelle, umgefallene Bäume ändern nichts.
- **Kleinkram:** `Props` stellt Autos, Strommasten, Heuballen, Toilettenhäuschen und anderes auf (Zahlen in
  `Landscapes.LOOKS`), `PropFactory` baut die Modelle, `Prop` bewegt ein einzelnes Stück. Für die Simulation gibt es
  ihn nicht: Er hält niemanden auf und ist kein Ziel. `Effects` meldet, was überfahren (`cross`), von einer Explosion
  erfasst (`blast`) oder von einer Kugel gestreift wird (`graze`), und jede Art antwortet darauf anders. Weil es nur
  Zierde ist, darf hier der Zufall des Rechners mitspielen, in der Simulation nicht. Menschen kommen nicht vor.
- **Tiere:** `Wildlife` setzt Herden und Vogelschwärme aus (`animals` in `Landscapes.LOOKS`), `AnimalFactory` baut die
  Modelle, Beine und Flügel bewegt `animal.gdshader`. Auch sie sind nur Zierde: Nichts kann sie treffen, sie weichen
  allem aus. Kommt ihnen etwas zu nahe oder kracht es, suchen sie sich die ruhigste Stelle der Karte und den Weg dorthin.
  Sie erschrecken nur vor Einheiten, die der Spieler selbst sieht, sonst verriete ihre Flucht den Gegner im Nebel.
- **Ortschaften:** Wo Häuser stehen, was sie aushalten und wer darin sitzt, sagt die Simulation (`RtsSimulation.lots`
  und `houses`). `Town` dreht jedes Haus zur Straße, legt Gleise und zeichnet Stellplätze.
  `HouseFactory` baut die Häuser in der Art der Landschaft, dazu Rathaus und Tankstelle. `Breakage` gibt ihnen
  dieselben Löcher, Ruß und Einstürze wie den Gebäuden der Spieler. Löcher, Ruß und Feuer sind
  Zierde, den Einsturz gibt die Simulation vor. Soldaten weichen den Mauern aus (`Town.outside`).
- **Zivile Gebäude:** `LandmarkFactory` baut die vier Modelle, `LandmarkView` zieht die Fahne des Besitzers auf und lässt sie mit
  `Breakage` einstürzen und wieder aus dem Schutt wachsen (`regrow`). Den Brand einer Raffinerie zeichnet `Effects.blaze`. `TrainView`
  fährt den Güterzug nach dem Fahrplan der Simulation, die selbst keinen Zug kennt: Er hupt und bremst vor Einheiten,
  die der Spieler sieht, und wartet, bis die Strecke frei ist. Der Nachschub kommt trotzdem pünktlich. `Town` verlängert die Gleise über den Kartenrand hinaus, damit er nicht aus dem Nichts kommt.
- **Menü:** `Menu` hat eine Startseite, die während der Partie auch Pausenmenü ist, und eigene Seiten: `Lobby` (Aufstellung mit
  `MapCard` und `MapSketch`), `SavesPage`, `CareerPage` und `SettingsPage`. `PlayersPanel` zeigt Mitspieler und Geschenke, `WatchBar`
  Tempo und Sicht beim Zuschauen. Wer zuschaut, hat als Spielernummer `main.NOBODY`, und kein Befehl kommt durch.
- **Vorspann und Menügefecht:** Beide zeigen eine gewöhnliche Partie zwischen zwei Computern. `MenuBattle` rechnet sie
  zuerst ohne Bild voraus, wenige Millisekunden je Bild, und springt dann über die Zwischenstände (`RtsSimulation.jump`)
  zu den Gefechten, die `RtsSimulation.battles` nennt. Liegt noch eine echte Partie in der Simulation, nimmt es deren
  Gefechte. Eine neue Karte baut es nur auf, solange die Startseite zu sehen ist, denn das ruckelt kurz. `Intro` filmt mit
  festem Zufall immer dieselbe Partie (`Intro.CAST`) in fünf Einstellungen. Die Kamera führt `Director` über
  `RtsCamera.film`: Er sucht Motive und eine Richtung ohne Wald und Mauern davor. Ohne Fenster und im Selbsttest ist
  alles aus (`MenuBattle.is_allowed`), sonst liefe den Tests die Zeit davon. Das Startbild nimmt `art/splash.gd` auf.
- **Oberfläche:** `hud.tscn` mit `Hud` (Vorräte, Meldungen), `CommandPanel` (Auswahl und Befehle) und
  `Minimap`. Das Auswahlfenster ist immer gleich breit und wächst nur nach oben, die Warteschlange hat feste Plätze.
  So verrutscht kein Knopf, während man klickt. `SellButton` fragt am Knopf selbst nach. `Handbook` ist das
  Feldhandbuch: Zahlen und die Übersicht, wer wen schlägt, kommen aus den Regeln (`Rules::time_to_destroy`), die
  Texte aus `Briefing`, die Tasten aus `Handbook.ORDERS`. Die Bilder auf den Knöpfen macht `Portraits` beim ersten Bedarf aus den Modellen des Spiels, sie müssen
  also nie nachgezogen werden. `Development` zeigt die Entwicklungswege, `Results` die Auswertung (`MatchReport` sammelt dafür die Zahlen und vergibt die Auszeichnungen, `CourseChart` zeichnet den Verlauf, `Timeline` die Zeitleiste), `Career` führt die dauerhafte Bilanz in `user://bilanz.cfg`, `CareerPage` zeigt sie. `Commander` sucht Bauplätze und Ziele, wählt danach den Mauszeiger (`Commander._act_at`) und zeichnet, was die Auswahl vorhat (`RtsSimulation.plans`). Kurze Erklärungen zu Einheiten, Gebäuden und Fraktionen stehen in `Briefing`.
- **Ton:** `Effects` meldet jeden Schuss und jede Explosion an `Sounds`. Jeder Klang hat eigene Stimmen, damit
  Gewehrfeuer keine Kanone verdrängt. Motoren, Ketten, Rotoren und Brände hört man nur von den nächsten Quellen.
  Gehört wird von einem Punkt zwischen Kamera und Boden. Bei Meldungen wird das Gefecht leiser
  (`default_bus_layout.tres`). Zu hören ist nur, was der Spieler auch sieht. Kanonen, Haubitzen und große
  Explosionen haben für die Ferne eigene Fassungen (`carries` in `Sounds.BATTLE`), in denen nur das Grollen bleibt.
  `Settings` regelt Gefecht, Sprache, Umgebung und Musik getrennt. `Music` spielt die Titelmusik in Vorspann und Hauptmenü.
- **Sprache:** `Speech` spielt Funksprüche in der Landessprache der Einheit und Lagemeldungen auf Deutsch. Die
  Satzlisten `game/assets/voices/*.json` ordnen jeden Satz einer Rolle (`armor`, `infantry`, `engineers`, `pilots`,
  `drones`, `staff`) und einem Anlass zu, auf Wunsch eigens für eine Einheit (`units`). Die Aufnahme heißt wie der Satz:
  `europe/armor/select_1.ogg`. In anderen Sprachen als Deutsch ist ein Satz ein Paar aus Original und Untertitel.
  `Commander.acted` nennt den Anlass und wer antwortet, `Main._react` nimmt einen Ton, wenn es keine Aufnahme gibt.
  Eine neue Sprache braucht deshalb nur eine Satzliste und Aufnahmen, keinen Code. Beim Schreiben zählt das Geschlecht der
  Stimme: Im Russischen und Ukrainischen heißt „verstanden“ bei einer Frau anders als bei einem Mann.
  Was Pioniere beim Bauen sagen, richtet sich nach der `form` des Werks (`Commander.WORKS`): Minen haben kein Fundament.
- **Lagerwarnung:** `View::home_stock` rechnet aus, wie viel Prozent noch in den Lagern liegen, die näher am eigenen
  Startplatz sind als an jedem anderen. Bei 25 und 0 Prozent warnt `Main._watch_stock` mit Text und Stimme.
- **Aufnahmen** macht `art/voices.py` mit ElevenLabs: Stimmen entwerfen, sprechen lassen, zur Kontrolle zurück in
  Text wandeln, Funkklang darüberlegen. Der Schlüssel liegt außerhalb des Projekts, die Rohfassungen in
  `hoerproben/` (nicht eingecheckt). Der Tarif hat weniger Stimmplätze als das Spiel Rollen, darum löscht `drop` eine
  Stimme wieder, sobald ihre Sätze aufgenommen sind. Für die Aufnahmen gilt `game/assets/voices/LIZENZ.md`, nicht die GPL.
- **Klangerzeugung** (`art/sounds`): Ein Knall (`battle.rs`, `Bang`) besteht aus Druckfront, Körper, Grundton und
  Grollen, danach kommt der Nachhall im Freien. Der Körper zwischen 120 und 700 Hz muss bleiben, sonst hört man
  über kleine Lautsprecher nur ein Prasseln. Blech (`buckle`) ist Rauschen durch stark gedämpfte Hohlräume. Reine
  Töne klängen nach Dose. Nur die Haubitze beruht auf einer fertigen Aufnahme (`recordings/howitzer.wav`). Ihre zweite
  Fassung ist tiefer gestimmt, die für die Ferne entsteht wie bei allen anderen.
- **Daten des Spielers** liegen in einem Ordner mit dem Namen des Spiels. `OldFolder` holt beim ersten Start ab, was
  noch unter dem früheren Namen „Command 2000 (Arbeitstitel)“ liegt.
- **Grafikstufen:** `Settings` schaltet Schatten, Kantenglättung, Umgebungsverdeckung und Grasdichte um. Ohne eigene
  Grafikkarte beginnt das Spiel mit „Mittel“.

## Karten-Editor

- **Entwurf** (`MapDraft`): Boden je Zelle und darüber eine Liste von Objekten mit ihrer Fläche. Objekte schützen ihren Platz
  samt der Fahrspur ringsum, darum kann beim Malen nichts entstehen, was die Simulation später ablehnt. Lesen und Schreiben
  ergibt wieder dieselbe Datei. Rückgängig merkt sich ganze Entwürfe, auch über „Neu“ und „Öffnen“ hinweg.
- **Spiegelung:** `MapDraft.images` liefert zu jeder Fläche ihre Spiegelbilder. Malen, Aufstellen, Verschieben und Wegräumen
  gehen alle darüber.
- **Prüfung** (`rts_sim::survey`): baut die Karte auf wie eine Partie und sucht von jedem Startplatz die Fahrwege zu allen
  Zielen. Fehler verhindern eine Partie, Hinweise nennen Startplätze, die es deutlich weiter haben als der beste. Dieselbe
  Prüfung müssen alle mitgelieferten Karten ohne Hinweis bestehen.
- **Fairness:** `survey::trial` lässt Computer mit gleicher Nation gegeneinander spielen und wechselt dabei Nation,
  Schwerpunkt und Reihenfolge. Die Brücke verteilt die Partien auf die Hälfte der Kerne (`trials.rs`). Auffällig ist eine
  Verteilung erst, wenn der Zufall sie nur in einem von zwanzig Fällen erklärt (Chi-Quadrat-Test).
- **Mitgelieferte Karten** zeichnet zum Teil `art/maps.py`. Ein Ausschnitt wird mehrfach gedreht oder gespiegelt, danach prüft
  `rts-headless survey` alle Karten und lässt auf Wunsch Partien laufen. Bei sechs und acht Startplätzen gleichen sich nicht
  alle Plätze. Ihre Lager und Abstände sind nach Messung ausgewogen, zwei Teams stehen sich dagegen immer genau gleich
  gegenüber. Ungleich wird eine Karte erfahrungsgemäß aus vier Gründen: Ein Zentrum erreicht beide nahen Lager (Abstand über 20
  Zellen hilft), es steht schräg zum Lager und die Transporter fahren doppelt so weit, jemand ist für zwei Nachbarn zugleich
  der nächste Gegner, oder das zweite Lager liegt offen neben dem des Nachbarn und kostet früh Transporter. Ölfelder machen
  dagegen kaum etwas aus: Auf „Gipfelring“ gewannen Osten und Westen mit zwei statt vier Feldern genauso oft. Wie viel zwei
  nahe Nachbarn ausmachen, zeigte „Seenplatte“: Die Plätze an den Seiten gewannen nur 13 von 183 Partien, bis die vier Ecken
  näher zusammenrückten. Baut der Computer an einem Platz kein zweites Zentrum, halbiert das dort den Nachschub. Ein Lager um
  wenige Zellen zu versetzen kann eine Karte deshalb kippen: Auf „Packeis“ fielen die Seiten so von 89 auf 2 Siege. Gleiches
  gilt, sobald für jemanden ein anderer Gegner der nächste wird, denn dorthin richtet er seine Truppe aus. Sanft wirkt nur der
  Weg zum Lager, solange keine der beiden Schwellen überschritten wird. Nach jeder Änderung ist neu zu messen, bei sechs und
  acht Plätzen mit 480 Partien: Eine Fassung von „Rangierbahnhof“ sah nach 160 ausgeglichen aus und war es nach 480 nicht.
- **Drei Plätze** gehen im Raster nicht durch Drehen auf. `Board.third` setzt Lager und Öl, `Board.fold` spiegelt das Gelände von
  rechts nach links.
- **Gespiegelte Plätze** sind nur gleich viel wert, wenn auch der Computer keine Seite bevorzugt. Er wich beim Graben immer
  zuerst zur selben Seite aus, und auf „Talsperre“ gewannen deshalb zwei Plätze 143 und die beiden gespiegelten 95 Partien.
  Seit er die Seite auslost, liegen alle vier gleichauf. Liegt der nächste Gegner genau schräg, zeigen die Tore zur
  Kartenmitte. Vorher zeigten sie immer nach Norden oder Süden, und auf „Oase“ gewannen oben und unten 304 Partien, links und
  rechts 206. Dasselbe gilt für das Fahren: Solange alle immer rechts auswichen, kamen die Transporter in der einen Basis
  besser an der eigenen Truppe vorbei als in der gespiegelten. Auf „Vorstadtring“ nahmen zwei Plätze deshalb in den ersten vier
  Minuten ein Fünftel weniger ein als ihre Spiegelbilder. Auch die Wegsuche entscheidet einen Gleichstand jetzt in jedem
  Viertel der Karte gespiegelt.
- **Fremde Karten** sind nur Text. `Landscapes.is_sound` weist alles ab, was keine Karte ist, ein Test füttert die Prüfung mit Müll.

## Pakete

`package.sh` baut unter Linux für alle drei Systeme.

- **Bibliothek:** `cargo zigbuild` übersetzt mit Zig als Linker. Für Linux gilt damit glibc 2.28 als Untergrenze, egal wie neu
  der Rechner ist, für macOS entsteht eine Datei für Intel und Apple zugleich. Alle landen in `target/export`, dort sucht
  `rts_bridge.gdextension` die Fassung für Exporte.
- **Godot** läuft dafür aus `.tools/export` mit eigenem Einstellungsordner (`_sc_`), damit die Vorlagen nicht bei denen des
  Benutzers liegen.
- **`export_presets.cfg`** nennt in `include_filter`, was Godot sonst auslässt: `.ron`, Karten und die Sätze der Funksprüche.
- **macOS** verlangt beim Export das Texturformat ASTC, darum steht `import_etc2_astc` in den Projekteinstellungen. Die
  Signatur ist die einfache von Godot (ad hoc), ohne Anmeldung bei Apple.
- **Selbstprüfung** (`SelfCheck`): Fertige Spiele starten keine Skripte von außen, also auch nicht `smoke.gd`. Mit `-- --probe`
  beginnt das Paket selbst auf jeder Karte eine Partie und meldet, was fehlt.

## Computergegner

`crates/sim/src/computer.rs` sieht die Welt durch denselben Nebel wie ein Mensch und gibt dieselben
Befehle. Die sechs Stufen (`computer/level.rs`) unterscheiden sich darin, wie oft er entscheidet, wie viel er ausbaut,
wann er angreift und welche Kniffe er kennt. Nur „Übermacht“ bekommt mehr Nachschub (`World::subsidize`), und das steht
überall dabei, wo die Stufe genannt wird. In jeder Runde

1. verteilt er Pioniere auf Baustellen und Schäden und untätige Transporter auf Lager,
2. gibt er Nachschub nach Dringlichkeit aus und spart auf den wichtigsten offenen Posten, solange
   Einnahmen hereinkommen,
3. wehrt er Fahrzeuge ab, die seinen Gebäuden zu nahe kommen, und schickt sonst eine Angriffswelle los,
   sobald genug Reserve beisammen ist,
4. lässt er ein Fahrzeug unerkundetes Gelände abfahren, falls er kein freies Lager oder Ölfeld mehr kennt.

Was im Folgenden für „Schwer“ gilt, gilt auch für „Elite“ und „Übermacht“. „Rekrut“ kennt nichts davon.

Je nach Stufe betreibt er bis zu einen, zwei oder vier Fördertürme, schließt sie an, flickt ihre Pipelines
und baut ab „Mittel“ bis zu vier Abwurfzonen. Fremde Pipelines beschießen seine Truppen nur, wenn sonst nichts zu tun ist.

Für die Zeit nach den Lagern sorgt er ab „Mittel“ vor (`provide_income`): Sind die Lager auf seiner Seite nur noch zu 75 Prozent
voll (`View::home_stock`), auf „Schwer“ zu 60, spart er nacheinander auf Fördertürme, den Heeresflugplatz und die Abwurfzonen,
solange kein Gegner in der Basis steht und die Truppe eine Mindeststärke hat. Vorher kam das erst nach allen anderen Ausbauten an
die Reihe, also nie, und er wurde in langen Partien immer schwächer. Gegen einen Gegner, der nur seine Basis hält, nahm er auf
„Mittel“ nach 30 Minuten noch 1.000 Nachschub je Minute ein, jetzt sind es 3.700. Gegen sein früheres Selbst gewinnt er trotzdem nur
jede zweite Partie, denn die meisten sind entschieden, bevor die Lager leer sind. Wer noch früher vorsorgt, verliert den ersten
großen Kampf: ab 85 Prozent gewann er nur noch 35 von 100.

Seine Truppe wartet 45 m vor der Basis auf den nächsten Angriff, aber nicht unbedingt auf der geraden Linie zum Gegner:
`pick_gathering_place` vergleicht fünf Richtungen bis 60 Grad zur Seite und nimmt die, in der die wenigsten eigenen
Gebäude stehen. Sonst parken Panzer in den Gassen, und neue kommen nicht aus der Fabrik. Plätze, die von der Kartenmitte
weg liegen, scheiden aus: Bei mehreren Gegnern liegt der nächste oft schon seitlich, und noch weiter zur Seite stünde die
Truppe hinter der Basis. An einem gewählten Platz hält er fest, bis ein anderer deutlich freier ist, und wer trotzdem in
einer Gasse steht, wird nachgeholt. Weiter hinaus geht es nicht: Schon bei 75 m stehen sich auf kleinen Karten beide Truppen so nah gegenüber, dass sie sich einzeln aufreiben,
statt gesammelt anzugreifen. Bunker, Gräben und Werkstatt bleiben an der Front (`front`), also geradeaus.

Auf „Mittel“ und „Schwer“ baut er eine Werkstatt an der Front und zieht angeschlagene Einheiten aus dem
Gefecht dorthin oder zum Lazarett zurück (`computer/care.rs`). Welche Ausbauten er kauft, richtet sich nach seiner Lage
(`computer/annex.rs`): ein Fließband nur mit reichlich Nachschub, einen Gefechtsstand nur mit Schlägen, einen Hangar nur,
wenn der Flugplatz schon beschossen wurde, sonst dort die Wartungshalle. Fehlt Strom,
bekommt zuerst ein Kraftwerk einen zweiten Block. Auf das Forschungszentrum spart er, sobald eine erste Truppe steht.
Solange es fehlt, kauft er erste Stufen anderer Wege.

Geforscht wird nur auf „Mittel“ und „Schwer“ (`computer/develop.rs`): zuerst, was den meisten Einheiten hilft, die er gerade
hat, und Schutzgitter erst, wenn ihm Drohnen begegnet sind. Täuschkörper zählen dreifach, weil sie eine teure Maschine ganz
retten; dafür geht er auch an seine Rücklage. Wer sich angeschlagen zurückzieht, nebelt sich ein. Mitten im Angriff
nahm der Nebel vor allem den eigenen Leuten die Sicht. Attrappen stellt er
neben die Gasse durch seine Stellung und ersetzt zerstörte.

Auf „Mittel“ und „Schwer“ sichert er die Seite zum Gegner mit Gräben, Sperren, Bunkern und Minen
(`computer/works.rs`), führt Gräben bis an seine Bunker, besetzt sie mit Trupps und lässt andere in Schützenpanzern
mitfahren. Steht sein Sammelplatz in einer Ortschaft, verschanzen sich Trupps in den Häusern (`computer/house.rs`). Für
Stellungen und Bunker sucht er Plätze mit freiem Schussfeld zum Gegner (`View::blind_shots`).

Alles, was er sucht oder vergleicht, muss von beiden Kartenhälften aus gleich aussehen: Bei Gleichstand entscheidet
`tie`, das Suchraster liegt mittig, und auch die Wegsuche zählt in der unteren Hälfte rückwärts. Sonst gewinnt auf einer
symmetrischen Karte ein Startplatz häufiger als der andere. Ab drei Startplätzen gibt es keine zwei Hälften mehr. Dort zählt `tie`
von der eigenen Basis aus, vorne zuerst, dann eine ausgeloste Seite, und die Tore zeigen in alle vier Richtungen zum Gegner.
Ausgelost ist dort auch, ob er vor dem zweiten Nachschubzentrum nach Öl bohrt.

Zivile Gebäude besetzt er mit Trupps seiner Reserve (`computer/landmark.rs`), auf „Leicht“ eines, auf „Mittel“ zwei und
auf „Schwer“ alle, die er halten kann. Ein Pionier bessert sie aus, und Ruinen auf seiner Seite der Karte baut er wieder auf,
wenn danach noch 1.000 Nachschub übrig sind. Besetzte Gebäude des Gegners sind Ziele für Störtrupps, wenn sie Nachschub liefern,
und für seine Flugzeuge. Auf „Leicht“ und „Mittel“ baut er dafür die Kaserne vor allem anderen. „Schwer“
bleibt beim Plan seines Schwerpunkts, denn dort kostete die vorgezogene Kaserne mehr, als die Gebäude einbrachten. Das erste
Gebäude auf diesem Plan zieht er ab „Mittel“ den Panzern vor (`starts_on_focus`), sonst käme es nie an die Reihe.

Weitere Nachschubzentren baut er nur dicht an einem Lager, das dritte erst mit genug Truppe zu ihrem Schutz. Findet er dort
keinen Platz, schickt er einen Kundschafter hin, denn meistens ist nur zu wenig erkundet, und spart nicht darauf: Ein Zentrum
mitten auf der Karte verlor er regelmäßig samt der Truppe, die es schützen sollte. Wächst seine Reserve
zweieinhalb Minuten lang nicht mehr, greift er auch mit einer kleineren Welle an. Nach sechs Minuten ohne Angriff genügt
ihm die Stärke der ersten. „Schwer“ stellt ab der dritten Minute erst diese erste Welle und eine Werkstatt auf, bevor
er weiter ausbaut, sonst überrannte ihn „Mittel“ auf kleinen Karten.

Seine Tore zeigen auf die Seite des Gegners. Als sie alle nach Süden zeigten, gewann zwischen gleichen Computern der
obere Startplatz 62 % der Partien, seither sind es 46 bis 50 %.

Auf „Mittel“ und „Schwer“ baut er einen Fliegerhorst, sobald seine Truppe steht und der Nachschub gerade reicht
(`computer/wings.rs`). Sparen lohnt sich dafür nicht. Jagdbomber schickt er zu zweit dorthin, wo sie nach Abzug der
bekannten Flugabwehr am meisten zerstören. Jäger kauft er erst, wenn er fremde Flugzeuge gesehen hat.

Auf „Mittel“ und „Schwer“ stellt er Aufklärer auf (`computer/recon.rs`), Radar und Störsender aber erst, wenn er
Haubitzen oder Drohnen des Gegners gesehen hat. Radar und Störsender bekommen einen Platz abseits der Wege seiner
Transporter, sonst würden sie ständig weggeschoben. Störsender und Drohnentrupps folgen einem Angriff mit Abstand.
Seine Schläge meiden bekannte Störsender.

Geht ihm alles aus, verkauft er: für einen Transporter, für einen neuen Anfang mit Pionier und Nachschubzentrum oder,
wenn es dafür nicht mehr reicht, für die letzten Panzer. Sonst stünden sich zwei Bankrotte ewig gegenüber.

Von der Karte kennt er nur Gelände und Startplätze. Die erste Angriffswelle fährt deshalb zum
Startplatz des Gegners. Findet sie dort nichts, sucht sie dort weiter, wo am längsten niemand
nachgesehen hat.

**Strategie** (`computer/strategy.rs`): Der Spieler legt Haltung und Schwerpunkt fest oder lässt sie auslosen.

- Die Haltung (`Stance`) verschiebt die Werte der Stufe: „Offensiv“ greift früher an und spart sich Stellungen, „Defensiv“
  baut mehr davon und kommt später mit größerer Übermacht. Bei „Störangriffe“ fährt ein kleiner, schneller Trupp zu
  Lagern und Nachschubzentren des Gegners, jagt Transporter und dreht ab, sobald sich jemand wehrt
  (`computer/raid.rs`). Kennt er noch keine Quelle, sucht er an den Lagern auf der Seite des Gegners.
- Vom Schwerpunkt (`Focus`: Panzer, Infanterie, Luft, Artillerie, Drohnen) hängt ab, welche Gebäude er nach dem ersten Werk
  baut und wie er seine Truppe mischt. Sieht er gegnerische Fluggeräte, stellt er mehr Flugabwehr auf.

Ab „Mittel“ prüft er seine Strategie (`computer/adapt.rs`): Nach jedem Angriff vergleicht er, was er verloren und was er
zerstört hat, und gibt nach einem Fehlschlag die Haltung auf. Den Schwerpunkt wechselt er, wenn ein anderer deutlich besser
zu dem passt, was er vom Heer des Gegners gesehen hat. Dafür merkt er sich vier Minuten lang jede gesichtete bewaffnete
Einheit und rechnet aus, welche eigenen Rollen im Tausch gut abschneiden (`computer/counter.rs`). `Game::strategies` hält den
Verlauf für die Auswertung fest, vorher zeigt ihn das Spiel nicht.

**Elite** nutzt drei weitere Kniffe (`computer/assault.rs`). Ein Angriff sammelt sich hundert Meter vor dem Ziel, statt
Fahrzeug für Fahrzeug einzutreffen. Ist die Spitze nur noch halb so viel wert wie die sichtbaren Verteidiger, bricht er ab.
Und mehrere schießen auf dasselbe Ziel, nämlich auf das, dessen Verlust den Gegner je Salve am meisten kostet. Dazu mischt er
schon die laufende Produktion nach dem, was er gesehen hat, baut das zweite Nachschubzentrum vor dem ersten Werk und
entscheidet zehnmal in der Sekunde. Gemessen brachte das gegen „Schwer“ den größten Gewinn: gezieltes Feuer, das frühe Zentrum und
der Verzicht auf Rücklagen beim Ausbau.

Vom Schwerpunkt hängt auch ab, welchen Entwicklungsweg er zuerst geht. Schläge führt er dorthin, wo sie nach
seiner Kenntnis am meisten zerstören.

**Mehrere Gegner:** Für jede Angriffswelle sucht er sich unter den nahen Gegnern einen aus (`pick_rival`). Griffe er immer den nächsten
an, bekämen manche Startplätze nie Besuch. Lager bei Verbündeten gelten als besetzt. Wird ein Verbündeter
in seiner Basis angegriffen, schickt er ihm die Truppe, die gerade zu Hause steht (`plight_of_ally`). Wer reich ist,
beschenkt alle fünfzehn Sekunden den ärmsten Verbündeten (`share`).

Er rechnet mit denselben Regeln wie der Kern und kann im Mehrspielermodus auf jedem Rechner mitlaufen,
ohne dass seine Befehle übertragen werden.

## Ausgleich der Fraktionen

Die Werte sind an zwei Stellen gemessen, denn eine allein täuscht:

- **Computer gegen Computer:** `cargo run --release -p rts-headless -- duel` zeigt die Siegquoten aller
  Paarungen. Ziel sind 40 bis 60 % für jede Fraktion auf jedem Schwierigkeitsgrad, zuletzt waren es 43 bis
  56 %. `--level` und `--seed` liefern unabhängige Stichproben: Bei 40 Partien je Paarung und Startplatz schwankt
  eine Quote noch um etwa drei Punkte. Die Computer machen dabei zufällige Denkpausen. Ohne sie liefe jede Partie fast gleich ab, und
  ein paar Ticks beim Aufbau entschieden, wer immer gewinnt.
- **Freies Feld:** Gleich viel Nachschub in Panzern soll gleich viel wert sein. Zuletzt lag der
  Unterschied bei höchstens 2 %. Vorher gab es Werte, bei denen die Computerpartien ausgeglichen
  waren, Russland aber fast jede offene Schlacht gewann.

Was dabei zählt, von stark nach schwach:

1. **Treffer bis zur Zerstörung.** Jeder Kampfpanzer hält fünf Treffer einer Panzerkanone aus, jeder
   Schützenpanzer drei, der BMPT Terminator vier. Ein Test achtet darauf, denn ein Treffer Unterschied entscheidet fast jede
   Schlacht.
2. **Reichweite.** Schon ein Meter ist zu spüren, deshalb liegen die Panzerkanonen bei 63 oder 64 m.
3. **Preis** auf freiem Feld, **Nachladezeit** beim Computer.
4. **Bauzeit** wirkt, sobald mehr Nachschub da ist, als die Werke verbrauchen. Seit es Öl gibt, ist das oft so,
   vor allem auf „Mittel“.

| Fraktion | Charakter |
|---|---|
| USA | der Kampfpanzer mit den meisten Trefferpunkten zu Beginn |
| Europa | schnelle, genaue Kanone, zäher und weitreichender Schützenpanzer, der am längsten braucht |
| China | der schnellste Kampfpanzer, streut mehr als westliches Gerät |
| Russland | günstig und schnell gebaut, streut mehr als westliches Gerät |
| Ukraine | beginnt mit altem, billigem Gerät, bekommt mit Punkten westliches |

Die Stufen sind deutlich gestaffelt. Gleiche Nation, zufällige Strategie, alle Karten für zwei, jede Paarung mit getauschten
Seiten: „Leicht“ schlägt „Rekrut“ in 97 % der Partien, „Mittel“ „Leicht“ in 91 %, „Schwer“ „Mittel“ in 91 %, „Elite“ „Schwer“
in 84 % und „Übermacht“ „Elite“ in 89 %. Haltungen und Schwerpunkte liegen untereinander meist zwischen 40 und 60 %, „Defensiv“ ist mit etwa 60 %
die stärkste. Zwischen „Leicht“ und „Schwer“ gibt den Ausschlag die Größe der ersten Angriffswelle. Kleine Angriffe schon nach
zwei Minuten schadeten „Schwer“ eher, weil sie an der Verteidigung verpufften.

## Vergleich mit dem Original

| Thema | Generals | Hier |
|---|---|---|
| Takt | 30 Hz | 30 Hz |
| Regeln | INI-Dateien | RON-Dateien, beim Laden geprüft |
| Zahlen | `float` | Festkomma |
| Trennung von der Anzeige | über Header durchlässig | eigenes Crate, vom Compiler erzwungen |
| Wegfindung | A* auf einem Raster mit Zonen | A* auf einem Raster, Zonen bei Bedarf |
| Wirtschaft | Nachschublager, Transporter je Fraktion verschieden | Nachschublager, Ölfelder mit Pipelines, Versorgungsflüge, für alle Fraktionen gleich |

## Bekannte Lücken

- Der Ausgleich beruht auf Partien des Computers gegen sich selbst und auf offenen Schlachten, nicht auf
  Partien zwischen Menschen.
- Die Wegfindung umfährt auch Gebäude, die der Spieler noch nicht entdeckt hat.
- Häuser, Felsen und Wald verdecken die Sicht auf das, was dahinter liegt, nicht. Häuser und Felsen halten nur Schüsse auf.
- Werkstatt, Forschungszentrum, Nachschubzentrum und Stellungen unterscheiden sich je Fraktion nur in Material,
  Dach und Zubehör, nicht im Grundriss.
- Eine Einheit hat nur eine Waffe. Zweitwaffen wie die Lenkflugkörper der Schützenpanzer fehlen, ebenso die
  Bordkanonen der Flugzeuge.
- Für die Simulation hat das Gelände Vor- und Nachteile, aber keine Höhe. Aus einem
  Hochhaus schießt niemand über das Haus davor hinweg, und Wracks, Fahrzeuge und Bäume halten keine Schüsse auf.
- Musik fehlt. Die Lautstärken sind gemessen, aber noch nicht nach Gehör abgestimmt.
- Wracks sind nur Dekoration, man fährt hindurch.
- Liegen zwei Lager so nah beieinander, dass ein Nachschubzentrum beide erreicht, nutzt der Computer nur das nähere. Die
  mitgelieferten Karten sind darauf abgestimmt, darum lässt sich das nicht ohne neue Messung aller Karten ändern.
- Die Pakete tragen keine gekaufte Signatur. Das für macOS ist noch auf keinem Mac gelaufen, das für Windows auf keinem
  Windows-Rechner. Geprüft sind dort nur Simulation und Netzwerk unter Wine: Eine Partie zwischen
  einem Linux- und einem Windows-Programm blieb auf beiden Seiten gleich.
