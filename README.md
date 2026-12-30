# Command 2027

**Ab 16 Jahren** · Gewalt, Kriegsthematik, Chats (Einstufung durch den Anbieter)

Echtzeitstrategie im Stil von Command & Conquer: Generals mit fünf Fraktionen: USA, Europa,
China, Russland und Ukraine. Gebaut wird nur, was heute wirklich bei der Truppe ist. Zielsysteme sind
Windows, macOS und Linux.

**Stand:** spielbares Gefecht mit bis zu acht Spielern in Teams, gegen den Computer oder mit anderen im Netz, mit
Basisbau, Wirtschaft, Entwicklungswegen, Spielständen und Wiederholungen auf dreißig Karten für zwei bis acht Spieler, dazu einem Karten-Editor.
Es gibt dreizehn Gebäude, die jede Fraktion auf ihre Art baut, dazu Gräben, Bunker, Panzersperren und Minen, und je Fraktion siebzehn Einheiten: Pionierfahrzeug, Transporter, Kampf- und
Schützenpanzer, Panzerhaubitze, Flugabwehr, Spähwagen, Artillerieradar, Störsender, Schützengruppe, Panzerabwehrtrupp,
Drohnentrupp, FPV-Trupp, Kampfhubschrauber, Aufklärungsdrohne, Jagdflugzeug und Jagdbomber. Es herrscht Nebel des Krieges, auch für den Computer. Die Ukraine beginnt mit
altem Gerät sowjetischer Herkunft und rüstet im Lauf der Partie um.

## Starten

Nötig sind [Rust](https://rustup.rs), `curl` und `unzip`, unter Windows nur Rust und die Git-Bash. Godot 4.7.2 lädt das Skript beim ersten
Mal selbst nach `.tools/`.

```sh
./run.sh          # spielen
./run.sh editor   # im Godot-Editor öffnen
./run.sh test     # alle Tests, mehrere nebeneinander
```

Unter Windows die Befehle in der Git-Bash ausführen. Das Spiel startet im Vollbild, Alt+Enter wechselt zum Fenster.

## Spielablauf

Jede Seite beginnt mit einer Kommandozentrale, einem Pionierfahrzeug, vier Panzern und 8.000
Nachschub. Es gewinnt das Team, das allen Gegnern alle Fahrzeuge und Gebäude zerstört.

**Aufstellung:** Unter „Gefecht“ wählst du die Karte und für jeden Platz, wer ihn besetzt (du, ein Computer oder
niemand), dazu Nation, Farbe, Team und Startplatz, bei einem Computer auch Stufe und Spielweise. Ein Klick auf eine Nummer in der Vorschau setzt dich dorthin. „Zwei Teams“
lässt Verbündete nebeneinander beginnen, den Gegnern genau gegenüber. Besetzt du
keinen Platz, spielen die Computer unter sich und du schaust zu. Die Auswahl merkt sich das Spiel.

**Verbündete** teilen, was sie sehen, schießen nicht aufeinander und siegen gemeinsam. Du kannst ihre Einheiten begleiten,
ihre Gebäude reparieren und ihnen über F10 Nachschub schenken. Deine Werkstätten und Lazarette helfen auch ihnen.
Computer verstärken einen Verbündeten, dessen Basis angegriffen wird, und geben ab, was sie übrig haben. Wer
ausscheidet, schaut seinem Team weiter zu.

1. Pionierfahrzeug wählen und ein **Nachschubzentrum** in die Nähe eines Lagers bauen. Ein
   Transporter ist dabei und beginnt von selbst zu pendeln. Jede Fahrt bringt 300 Nachschub.
2. Im Nachschubzentrum weitere Transporter bestellen. Leere Lager verschwinden, dann muss man sich
   auf der Karte ausbreiten.
3. Das **Fahrzeugwerk** bauen, es liefert Panzer, Haubitzen, Flugabwehr und Aufklärer. Aus der **Kaserne** kommen
   Trupps zu Fuß, vom **Heeresflugplatz** Hubschrauber und Drohnen, vom **Fliegerhorst** Flugzeuge.
4. Mit einem **Kraftwerk** für genug Strom sorgen. Fehlt welcher, arbeiten alle Werke langsamer,
   und Flugabwehrstellungen schießen nicht.
5. Die Basis mit **Panzerabwehr-** und **Flugabwehrstellungen** sichern, Trupps in Gräben und Bunkern
   unterbringen.
6. Neue Einnahmen erschließen, denn die Lager gehen zur Neige. Ist auf deiner Seite nur noch ein Viertel übrig,
   meldet sich der Gefechtsstand.

| Einnahmequelle | Ertrag | Schwachstelle |
|---|---|---|
| Transporter und Lager | 300 je Fahrt | Lager werden leer, Lastwagen sind leichte Beute |
| **Ölförderturm** auf einem Ölfeld | 600 in der Minute, versiegt nie | die meisten Felder liegen weit vor der Basis |
| Turm mit **Pipeline** zum Nachschubzentrum | 1.000 in der Minute | jedes zerstörte Stück unterbricht sie, Pioniere flicken sie |
| **Abwurfzone** (nach dem Heeresflugplatz, höchstens vier) | 1.500 alle zwei Minuten | das Transportflugzeug lässt sich abschießen |

Ölfelder sind dunkle Flecken mit roten Fähnchen, auf der Übersichtskarte schwarze Punkte. Die Pipeline bestellst du
beim fertigen Förderturm, den Weg sucht sie sich selbst. Fahrzeuge fahren darüber hinweg. Bei Strommangel fördern Türme
langsamer, und Flüge kommen seltener.

| Einheit | gut gegen | Vorsicht vor |
|---|---|---|
| Kampfpanzer | Fahrzeuge, Trupps | Panzerabwehrtrupps, Hubschraubern, Jagdbombern |
| Schützenpanzer | Schützengruppen, Hubschrauber | Kampfpanzern, Panzerabwehrtrupps |
| Panzerhaubitze | Gebäude und Gruppen aus 150 m | allem, was nah herankommt |
| Flugabwehr | alles, was fliegt | allem am Boden |
| Schützengruppe | andere Trupps | Panzern aller Art, Artillerie |
| Panzerabwehrtrupp | Panzer aller Art | Schützengruppen, Hubschraubern |
| Kampfhubschrauber | Panzer, Haubitzen, Panzerabwehrtrupps | Flugabwehr, Schützenpanzern |
| Aufklärungsdrohne | sieht weit, lenkt die Artillerie | Flugabwehr |
| Jagdflugzeug | alles, was fliegt | Flugabwehr; erreicht nichts am Boden |
| Jagdbomber | Gebäude, Panzer, Haubitzen | Flugabwehr, Jagdflugzeugen |
| Spähwagen | leichte Fahrzeuge, Trupps; im Stand getarnt, entdeckt Minen | allem mit größerer Kanone |
| Drohnentrupp | sieht im Stand doppelt so weit | fast allem |
| FPV-Trupp | Fahrzeuge aus 130 m, auch hinter Häusern und Felsen | allem, was nah herankommt; Störsendern, Flugabwehr |
| Artillerieradar | zeigt feuernde Haubitzen im Umkreis von über 200 m | allem, es ist unbewaffnet |
| Störsender | fremde Drohnen im Umkreis sehen nichts, Drohnenschläge gehen daneben | allem; wer sendet, wird entdeckt |

Haubitzen schießen weiter, als sie sehen. Eine Drohne, ein Spähwagen oder ein Schützenpanzer muss das Ziel für sie im
Blick haben. Drohnentrupp, Radar und Störsender arbeiten nur im Stand und brauchen zwei Sekunden, bis sie so weit sind.

**Der FPV-Trupp** hat drei Angriffsdrohnen dabei und baut im Stand etwa alle 24 Sekunden eine neue. Er steuert immer nur eine
und rührt sich dabei nicht von der Stelle, Befehle führt er danach aus. Fällt er, stürzt die Drohne ab. Von selbst greift er
nur Fahrzeuge und Gebäude an, für Trupps sind ihm die Drohnen zu schade. Auch für ihn muss jemand das Ziel sehen. Ein kleines
Bild über der Übersichtskarte zeigt den Anflug, ein Klick darauf springt dorthin. In den Einstellungen lässt es sich
abschalten. Europa und China setzen statt einer FPV-Drohne die HX-2 und die CH-901 ein.

**Flugzeuge** starten von einem **Fliegerhorst** mit vier Stellplätzen. Sie fliegen zum Ziel, werfen ab, kehren von selbst
zurück und stehen etwa zwanzig Sekunden lang zum Beladen auf ihrem Platz. Dort sind sie leichte Beute für alles, was am
Boden schießt. Ein Gebäude fliegen sie danach von selbst wieder an, bis es zerstört ist, außer man hält sie an oder ruft
sie zurück. Geht der Horst verloren, sind auch die Flugzeuge darauf verloren; wer gerade fliegt, sucht sich einen
freien Platz auf einem anderen Horst.

| Nation | Jagdflugzeug | Jagdbomber |
|---|---|---|
| USA | F-35A mit AIM-120 | F-15E mit GBU-31 |
| Europa | Eurofighter mit Meteor | Tornado mit GBU-54 |
| China | J-20 mit PL-15 | J-16 mit KD-88 |
| Russland | Su-35S mit R-77-1 | Su-34 mit FAB-500 und Gleitsatz UMPK |
| Ukraine | F-16AM mit AIM-120 | Su-25 mit AASM Hammer |

Ein Bewegungsbefehl lässt sie dort kreisen, bis der Treibstoff knapp wird. Auf Patrouille fliegen sie nach jedem Beladen
wieder los. Jäger auf dem Horst starten von selbst, wenn sich ein fremdes Fluggerät nähert, außer bei „Position halten“.
**Hubschrauber und Kampfdrohnen** landen auf dem **Heeresflugplatz**. Er hat drei Landeplätze, und nur dort werden sie instand
gesetzt, nicht in der Luft und nicht von der Werkstatt. Ein Rechtsklick auf den Flugplatz oder F6 lässt sie landen; sind
alle Plätze belegt, warten sie daneben, bis eine fertige Maschine Platz macht. Am Boden trifft sie jede Waffe, und mit
dem Flugplatz gehen auch sie verloren. Kleine Aufklärungsdrohnen landen nicht und werden nicht repariert.

**Täuschkörper** sind eine Forschung am Heeresflugplatz oder am Fliegerhorst. Danach stößt jeder Hubschrauber und jedes Flugzeug von
selbst Fackeln und Düppel aus, wenn eine Rakete nahe ist. Eine Salve lenkt etwa jede zweite Rakete ab, und
gegen Kanonen hilft sie nicht. Drei Salven sind an Bord, neue gibt es am Boden.

Eine einzelne Flugabwehr beschädigt Jagdbomber nur. Von zweien, die zusammen angreifen, verlieren sie gegen zwei
Flugabwehrfahrzeuge etwa jeden dritten, gegen vier fast jeden zweiten.

| Gelände | Vorteil | Nachteil |
|---|---|---|
| Ortschaft | Trupps nehmen 40 % weniger Schaden von direktem Feuer und 25 % weniger aus der Luft und von Artillerie | bremst Fahrzeuge, Räder am meisten; die Häuser stehen im Weg, und Bauplätze gibt es keine |
| Wald | tarnt, bis jemand schießt oder auf 28 m herankommt; 40 % weniger Schaden aus der Luft, Trupps auch 30 % weniger von direktem Feuer | bremst, Räder am meisten; Artillerie trifft Trupps härter; wer dort baut, muss erst roden |
| Anhöhe | 20 % mehr Sicht, 8 % mehr Reichweite | bremst |
| Straße | schneller, vor allem auf Rädern | |
| Sand, Schnee, Schlamm | Artillerie wirkt schwächer | bremst vor allem Räder |

Zeigst du mit der Maus auf besonderen Boden, steht über der Übersichtskarte, was er für die ausgewählte Einheit
bedeutet. Fluggeräte spüren vom Gelände nichts.

**Rodung:** Im Wald fällen Pioniere erst die Bäume, bevor sie bauen, ein Feld von vier mal vier Metern in 0,8 Sekunden. Für ein
Kraftwerk mitten im Wald braucht ein einzelner so 20 Sekunden länger, mehrere teilen sich die Arbeit. Neben dem Mauszeiger
steht die Dauer. Gerodetes bleibt frei, auch wenn du den Bau abbrichst, und Tarnung und Deckung sind dort weg.
Eine **Schneise** ist nur Rodung: Zieh sie im Reiter „Stellungen“ durch den Wald, dann kommen Fahrzeuge schnell hindurch.
Sie kostet nichts als Zeit. Der Computer rodet nur, wenn er sonst keinen Platz findet.

**Häuser** halten Fahrzeuge auf. Durch Wohnhäuser brechen Kettenfahrzeuge hindurch, wenn der Umweg zu groß wäre: Das
dauert zweieinhalb Sekunden und lässt das Haus einstürzen. An Wohnblocks, Rathaus und Tankstelle ist Schluss, bis sie
jemand zusammenschießt. Trupps verschanzen sich darin und schießen heraus, in einem Wohnhaus einer, im Wohnblock drei, im
Rathaus vier: Trupps wählen, Rechtsklick auf das Haus. Ihre Fahne auf dem Dach verrät sie. Stürzt das Haus ein, kommen sie
angeschlagen heraus. In ein besetztes Haus fährt niemand hinein.

Über jedem Haus, Bunker und Schützenpanzer steht je Platz ein Feld mit der Waffe des Trupps und seinem Zustand, freie Plätze
bleiben leer. Ist es ausgewählt, schickt ein Klick auf einen Trupp in der Leiste nur diesen hinaus, P alle. Beim Gegner siehst
du nur, dass ein Haus besetzt ist.

**Schusslinien:** Durch Häuser, Gebäude und hohe Felsen schießt niemand hindurch, die Mauer fängt den Schuss ab und nimmt
Schaden. Wer angreifen soll, fährt so weit, bis sein Ziel frei liegt. Haubitzen, Bomben und alles, was fliegt, treffen auch
dahinter. Flache Gebäude wie Fliegerhorst und Stellungen halten nichts auf, und über ein halb leeres Nachschublager
schießt man hinweg. Das Schussfeld ist als Linie am Boden zu sehen: bei Stellungen und Bunkern, wenn du sie planst oder
auswählst, bei einer einzelnen Einheit, solange du F oder Strg für einen Angriff gedrückt hast.

Autos, Heuballen, Strommasten und was sonst noch herumsteht, halten niemanden auf und geben keine Deckung. Drüberfahren
lohnt sich trotzdem.

Rehe, Rentiere, Kamele und Vogelschwärme flüchten vor allem, was sich ihnen nähert. Ihnen passiert nie etwas.

**Stellungen** stehen im dritten Reiter des Baumenüs:

| Stellung | Wirkung |
|---|---|
| **Schützengraben** (60 je Stück) | Mit gedrückter Maustaste ziehen. Trupps darin nehmen viel weniger Schaden, am wenigsten schützt er vor Drohnen. Sie bleiben auch beim Gehen getarnt, bis sie schießen oder jemand auf 28 m herankommt. Stößt er an einen Bunker, gehen Trupps gedeckt hinein und heraus |
| **Panzersperre** (50 je Stück) | Fahrzeuge müssen außen herum, Trupps gehen hindurch. Ganz verschließen lässt sich ein Weg nicht |
| **Bunker** (800) | Platz für einen Trupp, der herausschießt und dabei ein Viertel weiter reicht. Fällt der Bunker, kommt er mit halber Kraft heraus |
| **Minenfeld** (450) | Sechs Minen, die nur gegnerische Fahrzeuge auslösen. Sie bleiben verborgen, bis eine hochgeht, ein Pionier davorsteht oder eine Aufklärungsdrohne sie entdeckt. Pioniere räumen fremde Felder |
| **Schneise** (kostenlos) | Mit gedrückter Maustaste durch einen Wald ziehen. Pioniere fällen eine drei Felder breite Gasse. Ziehst du sie ab, bleibt der Rest stehen |
| **Panzerattrappe** (120) | Aufblasbar und aus der Ferne nicht vom eigenen Kampfpanzer zu unterscheiden, auch für den Computer. Fällt beim ersten Treffer zusammen, aus der Nähe ist sie durchschaut |

Schützenpanzer nehmen einen Trupp mit: Trupp wählen, Rechtsklick auf das Fahrzeug. Wer darin sitzt, sieht und
schießt nicht. P lässt ihn aussteigen, ebenso aus Bunkern und Häusern.

**Nebelwand:** Kampf- und Schützenpanzer nebeln sich mit N ein. Im Rauch sind sie zwölf Sekunden lang nur aus der Nähe zu
sehen, und Lenkwaffen verlieren meistens ihr Ziel. Sie selbst sehen dabei auch nichts. Das Nachladen dauert 45 Sekunden.

**Entwicklung:** Für zerstörte Gegner gibt es Punkte, einen je 100 Nachschub ihres Preises. Mit R öffnest du die
Entwicklung und kaufst dafür neue Einheiten, Verbesserungen und Schläge aus der Ferne. Die Ukraine wählt zwischen
Lieferungen aus den USA und aus Europa: Ab der zweiten Stufe des einen Wegs ist der andere verschlossen. Ihre eigenen
Drohnen und Marschflugkörper passen zu beiden. Bei den anderen Nationen schließen sich Panzer und Drohnen aus, die
Fernwaffen passen zu beiden:

| Nation | Panzer | Drohnen | Fernwaffen |
|---|---|---|---|
| USA | M829A4 → Trophy → M88A2 Hercules | Switchblade 600 → MQ-1C Gray Eagle → Salve | Excalibur → HIMARS → Tomahawk |
| Europa | DM63 → Trophy → Büffel | Warmate → Bayraktar TB2 → Salve | SMArt 155 → MARS II → Taurus |
| China | Reaktivpanzerung → GL-6 → Bergepanzer | ASN-301 → GJ-2 → Salve | WS-35 → PHL-16 → CJ-10 |
| Russland | Relikt → BMPT Terminator → BREM-1M | Lancet → Orion → Salve | Krasnopol → Tornado-S → Iskander-M |

Die erste Stufe jedes Wegs steht sofort offen, für die zweite und dritte brauchst du ein **Forschungszentrum**.

**Instandsetzung:** Eine **Werkstatt** setzt Fahrzeuge im Umkreis von 40 m instand, Fluggeräte müssen dafür landen. In der Nähe eines
**Lazaretts** kehren gefallene Soldaten zu ihrem Trupp zurück. Beides ruht bei Strommangel und zehn Sekunden lang nach
jedem Treffer. Solange eine Werkstatt arbeitet, brennt in ihrer Halle Licht, der Kran fährt, und Monteure laufen zum Fahrzeug.
Die Bergepanzer der Entwicklung brauchen keine Werkstatt, sie wirken überall.

**Forschung:** Einige Gebäude entwickeln neben ihrer Arbeit Ausrüstung. Das kostet Nachschub statt Punkte, gilt auch für
schon gebaute Einheiten, und keine Forschung schließt eine andere aus.

| Gebäude | Forschung | Wirkung |
|---|---|---|
| Fahrzeugwerk | Tarnausstattung (900) | Haubitzen, Flugabwehr, Radare und Störsender sind im Stand getarnt, bis sie schießen |
| Fahrzeugwerk | Drohnenschutzgitter (800) | Drohnen richten an Kampf- und Schützenpanzern 40 % weniger Schaden an |
| Kaserne | Schutzwesten (700) | Trupps nehmen 15 % weniger Schaden |
| Kaserne | Nachtsichtgeräte (800) | Trupps sehen 15 % weiter und treffen genauer |
| Nachschubzentrum | Gepanzerte Fahrerhäuser (600) | Transporter nehmen 30 % weniger Schaden |
| Heeresflugplatz oder Fliegerhorst | Täuschkörper (900) | Hubschrauber und Flugzeuge lenken anfliegende Raketen ab, drei Salven je Maschine |

Jede Nation setzt dafür ihr eigenes Gerät ein, das der Hinweis am Knopf nennt. Wo es keinen Beleg gibt, fehlt die
Forschung: den USA die Drohnenschutzgitter, der Ukraine die gepanzerten Fahrerhäuser.

**Ausbauten:** Jedes größere Gebäude hat Platz für genau einen Ausbau, und die Wahl gilt für immer. Er wächst ohne Pionier
und ist von weitem zu erkennen.

| Gebäude | Entweder | Oder |
|---|---|---|
| Kommandozentrale | Radar: sieht weiter und zeigt alle Fluggeräte im Umkreis von 260 m | Gefechtsstand: Schläge laden 35 % schneller |
| Nachschubzentrum | Zweite Laderampe: 15 % mehr je Lieferung, in halber Zeit entladen | Bunkerlager: 45 % weniger Schaden |
| Kraftwerk | Zweiter Block: 7 Strom mehr | Notstromaggregate: Stellungen, Radare und Werkstätten laufen auch bei Strommangel |
| Fahrzeugwerk | Fließband: zwei Fahrzeuge zugleich | Panzerungswerkstatt: neue Fahrzeuge nehmen 12 % weniger Schaden |
| Kaserne | Lazarett | Übungsplatz: neue Trupps sind schon „Erfahren“ |
| Heeresflugplatz | Hangar: Maschinen am Boden nehmen 65 % weniger Schaden und überstehen angeschlagen, wenn der Platz zerstört wird | Wartungshalle: 60 % schneller instand gesetzt und nachgeladen |
| Fliegerhorst | Hangar: wie beim Heeresflugplatz | Wartungshalle: 40 % schneller beladen und instand gesetzt |

**Zivile Gebäude:** Auf jeder Karte stehen Gebäude, die niemandem gehören. Ein Trupp, der zehn Sekunden lang
ungestört danebensteht, besetzt sie: anwählen und mit rechts auf das Gebäude klicken. Fahrzeuge können das nicht, sie
verhindern es aber, solange sie in der Nähe sind. Das Gebäude bleibt deins, bis ein anderer Trupp es übernimmt.
Die Karte zeigt sie als Rauten, und die Fahne am Mast verrät den Besitzer.

| Gebäude | Nutzen | Trefferpunkte | Wiederaufbau |
|---|---|---|---|
| Krankenhaus | Bringt gefallene Soldaten im Umkreis von 70 m zu ihrem Trupp zurück | 2.600 | 800 |
| Funkturm | Sieht 112 m weit und erkennt Fluggeräte im Umkreis von 260 m | 1.400 | 600 |
| Raffinerie | 100 Nachschub alle 20 Sekunden | 2.400 | 1.000 |
| Bahnhof | Ein Güterzug bringt alle zwei Minuten 900 Nachschub | 3.000 | 1.000 |

Von selbst schießt niemand auf ein ziviles Gebäude. Hält es der Gegner, greifen es Fahrzeuge und Flugzeuge nach einem
Rechtsklick an. Ist ein Trupp dabei, besetzt er es lieber, dann hilft ein Angriffsmarsch darauf. Eines, das niemandem gehört,
lässt sich mit Strg und Klick beschießen. Schäden bessern Pioniere kostenlos aus. Zerstört bleibt eine Ruine, die nichts mehr
bringt und die niemand besetzen kann, bis Pioniere sie gegen Nachschub wieder aufbauen. Danach gehört sie niemandem.
Eine zerstörte Raffinerie brennt 40 Sekunden lang und beschädigt alles, was näher als 14 Meter danebensteht.

**Ränge:** Wer Gegner zerstört, sammelt Erfahrung. Hat eine Einheit so viel zerstört, wie sie selbst gekostet hat,
ist sie „Erfahren“, später „Veteran“ und „Elite“. Sie trifft besser und schießt schneller, Elite hält auch mehr aus und
setzt sich schneller instand. Winkel über der Einheit zeigen den Rang.

**Schläge** löst du mit den Knöpfen rechts oben aus und klickst dann auf das Ziel. Es muss erkundet sein. Beide Seiten
werden gewarnt, und Flugabwehr in der Nähe der Flugbahn kann die Geschosse abfangen.

Gebäude und Fahrzeuge kosten sofort ihren vollen Preis. Wer einen Bau abbricht oder ein Fahrzeug
aus der Warteschlange streicht, bekommt alles zurück, ein Verkauf bringt die Hälfte. Schäden mindern
beides, und wer in den letzten zehn Sekunden getroffen wurde, lässt sich gar nicht verkaufen.

Pioniere mit eingeschalteter Auto-Reparatur bessern von selbst alles im Umkreis von 90 m aus, sobald dort
zehn Sekunden Ruhe herrscht, und kehren danach auf ihren Platz zurück. Ein Schraubenschlüssel zeigt, woran
gerade gearbeitet wird.

Unerkundetes Gelände ist fast schwarz, erkundetes halb dunkel. Gegnerische Fahrzeuge siehst du nur in
Sichtweite deiner Einheiten und Gebäude, entdeckte Gebäude bleiben stehen, wie sie zuletzt aussahen.
Schützenpanzer sehen am weitesten.

Der Computer sieht nicht mehr als du und lernt deine Truppe nur kennen, indem er sie aufklärt. Seine sechs Stufen:

| Stufe | Spielweise |
|---|---|
| Rekrut | baut wenig, kommt frühestens nach neun Minuten mit drei Panzern |
| Leicht | kommt frühestens nach sechs Minuten |
| Mittel | baut ein zweites Nachschubzentrum, Flugplatz und Stellungen, forscht und kommt nach etwa vier Minuten |
| Schwer | sammelt erst eine dreimal so starke Truppe und kommt damit nach etwa fünf Minuten |
| Elite | sammelt seinen Angriff vor deiner Basis, bündelt das Feuer, bricht rechtzeitig ab und baut, was gegen deine Truppe hilft |
| Übermacht +30 % | spielt wie „Elite“ und bekommt als einziger 30 % mehr Nachschub |

Ab „Mittel“ sorgt er vor, bevor die Lager leer sind: mit Fördertürmen und bis zu vier Abwurfzonen.
Jede Stufe schlägt die vorige in mehr als acht von zehn Partien. Für jeden Computer kannst du auch die Spielweise wählen oder
auslosen lassen: eine Haltung (offensiv, ausgewogen, defensiv oder Störangriffe auf deinen Nachschub) und einen
Schwerpunkt (Panzer, Infanterie, Luft, Artillerie oder Drohnen). Ab „Mittel“ ändert er beides, wenn sein Angriff
scheitert oder er sieht, dass dir etwas fehlt, zum Beispiel Flugabwehr. Wie er gespielt hat, verrät die Auswertung am Ende.

**Auswertung:** Am Ende vergleichen vier Reiter alle Spieler. Die Übersicht zeigt die Bilanz, die Spielweise der Computer
und Auszeichnungen, etwa für den Panzerknacker oder den Nachschubmeister. Der Verlauf zeichnet Truppen, Einnahmen,
Ausgaben, Verluste und Zerstörtes über die Zeit. „Einheiten“ nennt je Typ, wie viele gebaut und verloren wurden, was sie
zerstört haben und wovon sie zerstört wurden. „Wirtschaft“ sagt, woher der Nachschub kam und wohin er ging. Darunter liegt
eine Zeitleiste mit den größten Gefechten und den Wendepunkten jedes Spielers: Ein Klick springt in der Wiederholung
genau dorthin.

**Bilanz:** Eine Seite im Hauptmenü führt Buch über alle Partien, die du zu Ende gespielt hast: Siege, Serien, Spielzeit,
deine Quote je Nation, Gegner und Karte und deine erfolgreichsten Einheiten. Jede Partie zählt einmal, mit ihrem ersten
Ergebnis. Die Zahlen bleiben auf deinem Rechner und lassen sich dort auch löschen.

**Vorspann und Hauptmenü:** Beim Start zeigt ein kurzer Vorspann, worum es geht. Er ist kein Video, das Spiel zeichnet ihn
selbst, und jede Taste überspringt ihn. Hinter dem Hauptmenü laufen danach die größten Gefechte deiner letzten Partie, ohne
eine solche kämpfen zwei Computer. Beides lässt sich in den Einstellungen unter „Bild“ abschalten. Die Titelmusik hat unter
„Ton“ einen eigenen Regler und schweigt während der Partie.

**Spielstände und Wiederholungen:** F8 speichert schnell, F9 lädt diesen Stand, weitere legst du im Menü mit eigenem Namen
an. Alle fünf Minuten speichert das Spiel von selbst. Jeder Spielstand enthält die ganze Partie von Anfang an und lässt
sich deshalb auch als Wiederholung ansehen: mit bis zu achtfachem Tempo und aus der Sicht jedes Spielers. Ein Klick auf
den Balken springt vor und zurück. Die letzte beendete Partie bleibt immer erhalten. Spielstände passen nur zu der Fassung des Spiels, mit der sie entstanden sind.

**Karten-Editor:** Im Hauptmenü öffnest du eine leere Karte oder nimmst eine mitgelieferte als Vorlage. Links wählst du
Gelände oder Objekte, die linke Maustaste malt und stellt auf, die rechte räumt weg, die mittlere verschiebt den
Ausschnitt. Gespiegelt entsteht alles auf jeder Seite zugleich. Rechts steht, was noch nicht stimmt und wie weit es jeder
Startplatz zu Lagern, Öl und Gegnern hat. „Fairness messen“ lässt dazu Computer gegeneinander spielen. „Ansehen“ und
„Testen“ wechseln sofort auf die Karte und wieder zurück.

Jede eigene Karte ist eine einzelne Textdatei, unter Linux in `~/.local/share/Command 2027/karten`,
unter Windows in `%APPDATA%\Command 2027\karten`, unter macOS in `~/Library/Application Support/Command 2027/karten`.
„Öffnen“ zeigt diesen Ordner. Zum Weitergeben genügt die Datei. Wer sie bekommt, zieht sie in das Fenster des
Editors oder wählt „Datei importieren“.

**Funk:** Wer ausgewählt wird oder einen Befehl bekommt, antwortet in seiner Landessprache: Englisch, Deutsch,
Chinesisch, Russisch oder Ukrainisch. Fremde Sprachen haben deutsche Untertitel. Die Lage meldet der Gefechtsstand immer
auf Deutsch. In den Einstellungen lassen sich Gefecht, Sprache, Umgebung und Musik einzeln regeln und die Untertitel umstellen.

**Partie-Regeln:** Unter der Aufstellung steht, was für dieses Gefecht gilt: Nachschub zu Beginn, Spieltempo von 50 bis
200 %, eine Friedenszeit ohne Schüsse, ein Zeitlimit (dann siegt, wer Gegner im höheren Wert zerstört hat), ob der Verlust
der letzten Kommandozentrale schon das Ende ist, ob die Karte bekannt oder ganz aufgedeckt ist und ob es Schläge gibt.
Friedenszeit und Restzeit zeigt die Uhr oben rechts.

**Mehrspieler:** Bis zu acht Menschen spielen über „Mehrspieler“ zusammen oder gegeneinander, freie Plätze übernimmt auf
Wunsch der Computer. Wer eine Runde eröffnet, bestimmt Karte und Regeln, eigene Karten bekommen die anderen dabei
mitgeschickt. In demselben Netz erscheint die Runde bei allen von selbst in der Liste, sonst tritt man über die Adresse bei.
Über das Internet geht es mit einem Raumcode aus sechs Zeichen, ohne am Router etwas einzustellen. Dafür muss ein
[Vermittlungsserver](docs/server.md) laufen. Voreingestellt ist einer auf
`www.retroduell.de`. Nur wer eine Runde über das Internet eröffnet oder einen Raumcode eingibt,
verbindet sich mit ihm. Er sieht dabei wie jeder Server die IP-Adresse, reicht die Daten der Partie weiter und speichert nichts.
Verschlüsselt ist die Verbindung nicht: Wer sie abhört, kann Namen und Chat mitlesen.
Alle brauchen dieselbe Version des Spiels, das Betriebssystem ist egal. Bricht eine Verbindung ab, wartet die Partie eine
Minute, dann vertritt ein Computer den Fehlenden, bis er zurück ist. Endet das Spiel des Gastgebers, können die anderen
allein weiterspielen. Fragt die Firewall beim ersten Mal nach, muss der Gastgeber das Spiel zulassen (TCP-Port 27027, für
die Suche UDP 27028 bis 27031).

**Einstellungen:** Jede Taste lässt sich umlegen, und Befehle gehen wahlweise mit der linken statt der rechten Maustaste.
Schatten, Effekte, Kantenglättung, Bewuchs, Wetter, Bildrate, Helligkeit und Bildschirm sind einzeln wählbar, dazu gibt es
drei Voreinstellungen. Für bessere Lesbarkeit sorgen Farben für Farbenblinde, größere Untertitel und Lebensbalken, die
immer, nur bei Schäden oder nur bei Ausgewählten zu sehen sind.

## Bedienung

Die Tabelle nennt die Tasten ab Werk. Alle Tasten außer Esc, Enter, Entf und den Ziffern lassen sich in den Einstellungen
ändern, das Feldhandbuch (F1) zeigt immer die geltenden.

| Eingabe | Wirkung |
|---|---|
| Linksklick, Rahmen | auswählen, mit Umschalt hinzufügen |
| Doppelklick | alle sichtbaren Fahrzeuge dieses Typs |
| Rechtsklick | bewegen, angreifen, Nachschub holen, weiterbauen oder reparieren. Was geschieht, zeigt vorher der Mauszeiger |
| Strg + Klick | die Auswahl beschießt diesen Punkt, auch wenn dort niemand zu sehen ist, bis sie einen neuen Befehl bekommt |
| Rechtsklick auf Haus, Bunker oder Schützenpanzer | gewählte Trupps besetzen es oder steigen ein |
| Rechtsklick auf Fliegerhorst oder Heeresflugplatz | gewählte Flugzeuge kehren zurück, Hubschrauber und Kampfdrohnen landen |
| P | Trupps steigen aus |
| Linksklick und ziehen bei Graben und Panzersperre | Länge und Richtung festlegen; Umschalt behält das Werkzeug |
| Rechtsklick bei gewähltem Gebäude | Sammelpunkt setzen |
| C, V, B, N, M, G, H, J, K, L | Gebäude oder Einheit aus der Leiste unten bauen |
| M bei gewähltem Pionier | im Baumenü zwischen Wirtschaft, Militär und Stellungen wechseln |
| Linksklick bei der Platzsuche | bauen; zieht man vor dem Loslassen, zeigt das Tor dorthin. Der Platz rückt von selbst bis zu 16 m zurecht |
| R | bei der Platzsuche das Gebäude drehen, sonst Entwicklung öffnen und schließen |
| Z, U, I, O (die Reihe über dem Bauen) | Schlag auslösen, dann Linksklick auf das Ziel |
| Umschalt + Klick auf das Bild, Rechtsklick darauf | fünf bestellen, eine Bestellung streichen |
| Entf, zweimal | gewähltes Gebäude verkaufen oder Bau abbrechen, der erste Druck fragt nach |
| Y bei gewähltem Pionier | Auto-Reparatur ein- und ausschalten |
| F1 | Feldhandbuch: Einheiten, Gebäude, Gelände, Befehle und wer wen schlägt. Hält das Gefecht an und zeigt, was gerade ausgewählt ist |
| F, dann Linksklick | Angriffsmarsch. Auf einem Gegner greift die Auswahl genau diesen an |
| F, X bei gewähltem Gebäude | Forschung beginnen, noch einmal: abbrechen |
| N | Nebelwand (nicht, wenn ein Pionier mit ausgewählt ist: dann baut die Taste) |
| Umschalt + Rechtsklick | Wegpunkt oder weiteres Ziel anhängen |
| F2, F3 | Position halten, Feuer einstellen – beides gilt, bis man es wieder abschaltet |
| F4, dann Linksklick | Patrouille, mit Umschalt über mehrere Punkte |
| F5, dann Linksklick auf eine eigene Einheit | begleiten |
| F6 | Rückzug zur Werkstatt oder zum Lazarett, Fluggeräte auf ihren Flugplatz |
| X, T, F7 | Halt, alle Kampfeinheiten außer Flugzeugen auswählen, alle Flugzeuge auswählen |
| Tab | nächsten untätigen Pionier oder Transporter auswählen |
| Strg+1–9, 1–9 | Gruppe merken, Gruppe wählen; zweimal kurz hintereinander springt zu ihr. Die Nummer steht über jeder Einheit |
| WASD, Pfeile, Bildschirmrand, mit der mittleren Maustaste ziehen | Kamera verschieben, das Tempo steht in den Einstellungen |
| Q/E, Mausrad | Kamera drehen, zoomen |
| Linksklick auf die Übersichtskarte | dorthin springen |
| Rechtsklick auf die Übersichtskarte | Auswahl dorthin schicken |
| Leertaste | zum letzten Angriff springen |
| F8, F9 | schnell speichern, diesen Stand laden |
| F10 | wer mitspielt, und Nachschub für Verbündete |
| Esc | Bauplatzsuche abbrechen, sonst Pause. Eine gemeinsame Partie läuft dabei weiter |
| `-` und `+` (nicht die am Ziffernblock) | langsamer und schneller spielen |
| Alt+Enter | zwischen Vollbild und Fenster wechseln |
| Enter, Umschalt+Enter | in einer gemeinsamen Partie den Verbündeten schreiben, allen schreiben |
| Alt+Klick im Gelände oder auf der Übersichtskarte | Verbündeten diese Stelle zeigen |

## Weitergeben

```sh
./package.sh                      # Pakete für Linux, Windows und macOS nach build/pakete
./package.sh linux                # nur eines
./package.sh server               # der Vermittlungsserver für Partien über das Internet
```

Das Skript läuft unter Linux und baut von dort aus für alle drei Systeme, einen Mac oder Windows-Rechner braucht es
nicht. Beim ersten Mal lädt es die Exportvorlagen von Godot (1,2 GB) und den Compiler Zig nach `.tools/`. Jedes Paket
ist eine Zip-Datei zum Auspacken und Starten, mit Anleitung und allen Lizenzen. Eine gekaufte Signatur haben die Pakete nicht, darum
fragen Windows und macOS beim ersten Start nach. Was dann zu tun ist, steht in der `LIESMICH.txt`.

Ob ein fertiges Paket vollständig ist, prüft es selbst: `"./Command 2027.x86_64" --headless -- --probe`.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `crates/sim` | Simulationskern in Rust, ohne Godot und ohne Fließkommazahlen |
| `crates/net` | Runden mit mehreren Menschen: Raum, gemeinsamer Takt, Suche im eigenen Netz |
| `crates/relay` | Vermittlungsserver für Partien über das Internet |
| `crates/bridge` | Verbindung zu Godot |
| `crates/headless` | Partien ohne Grafik: Vergleich zwischen Systemen, Rechenzeit, Computer gegen Computer, Prüfung der Karten |
| `game/data` | Einheiten, Gebäude, Waffen, Schadenstabelle, Szenario und Karten als Text |
| `game/scenes`, `game/scripts` | Darstellung und Bedienung in Godot |
| `game/assets`, `art` | Texturen, Symbole, Klänge und die Werkzeuge, die sie erzeugen |

Warum das so aufgeteilt ist, steht in [docs/architektur.md](docs/architektur.md).

## Neue Inhalte

Einheiten stehen in `game/data/units.ron`, Waffen in `weapons.ron`. Jede Einheit braucht unter
`reality` ihre echte Bewaffnung und eine Quelle dafür, dass sie bei der Truppe eingeführt ist.
Ohne diese Angaben lädt das Spiel nicht. Ihr Aussehen legen die Dateien `game/scripts/*_factory.gd` fest.

Entwicklungswege stehen in `game/data/upgrades.ron`, auch jede Stufe braucht einen Beleg. Schläge sind gewöhnliche
Waffen, ihre Geschosse baut `game/scripts/missile_factory.gd`.

Forschung steht in `game/data/projects.ron`, mit einem Beleg je Nation. Fehlt eine Nation, bekommt sie die Forschung nicht.

Gebäude stehen in `game/data/structures.ron`, ihr Aussehen in `game/scripts/structure_factory.gd`,
die sechs großen Gebäude je Fraktion in `american_buildings.gd` und den anderen Dateien mit dieser Endung.

Was Gelände bewirkt, steht in `game/data/terrain.ron`, was Ränge bringen, in `ranks.ron`.

Karten entstehen am einfachsten im Karten-Editor. Es sind Textdateien in `game/data/maps`, ein Zeichen steht für vier Meter: `.` Boden, `~` Wasser,
`#` Fels, `f` Wald, `^` Hügel, `=` Straße, `:` weicher Boden, `$` Nachschublager (`%`, wenn es hochkant steht), `o` Ölfeld,
`1` bis `8` Startplätze. In Ortschaften stehen `h` für Wohnhäuser und `H` für Wohnblocks (je 3 × 3 Zeichen eines), `R`
und `T` für Rathaus und Tankstelle, `P` für Parkplätze und `g` für Gleise. `K`, `F`, `E` und `B` bezeichnen die Mitte von Krankenhaus,
Funkturm, Raffinerie und Bahnhof. Größe, Nutzen und Trefferpunkte dieser zivilen Gebäude stehen in `game/data/landmarks.ron`,
was Häuser aushalten, in `houses.ron`. Wo ein Gebäude Schüsse aufhält, zeigt dort sein Muster `bulk`.
Darüber stehen Name, Landschaft (`temperate`, `steppe`, `desert`, `arctic`, `coast`, `alpine`, `industrial`, `suburb`) und Beschreibung, siehe `flusstal.txt`.
Neue Karten kommen außerdem in die Liste `MAPS` in `game/scripts/landscapes.gd`.

Fünfundzwanzig der Karten zeichnet `python3 art/maps.py`: Dort steht je Karte nur ein Ausschnitt, der sich dreht oder spiegelt, damit
es kein Startplatz besser hat. Ob eine Karte in Ordnung und wie fair sie ist, zeigt
`cargo run --release -p rts-headless -- survey --map oase --matches 48`.

## Lizenz und Herkunft

Die Texturen beruhen auf Fotografien von ambientCG (CC0), die Titelmusik ist „War Theme“ von Spring Spring
(OpenGameArt, CC0), die Schrift ist Barlow (SIL Open Font License), siehe
[game/assets/QUELLEN.md](game/assets/QUELLEN.md). Aus dem Original stammt keine Grafik.

Copyright (C) 2026 nicohilgert79. GPL-3.0-or-later, siehe [LICENSE](LICENSE). Ausgenommen sind nur die Sprachaufnahmen und der Schuss der Haubitze: Sie
entstanden mit ElevenLabs und haben einen [eigenen Hinweis](game/assets/voices/LIZENZ.md).

Vorbild für Architektur und Spielmechanik ist der von Electronic Arts unter GPLv3 veröffentlichte
[Quellcode von Generals](https://github.com/electronicarts/CnC_Generals_Zero_Hour). Bisher ist
kein Code daraus übernommen. Falls sich das ändert, müssen die betroffenen Dateien den
Urheberhinweis von EA und die Zusatzbedingungen aus dessen Lizenz tragen.

Die Fahrzeuge, Flugzeuge und Waffen tragen ihre wirklichen Namen und sind ihren Vorbildern nachempfunden, damit das Spiel
die Wirklichkeit abbildet. Die Modelle sind eigene Arbeit, Marken gehören ihren Inhabern. Dieses Projekt steht in keiner
Verbindung zu Herstellern, Streitkräften oder Regierungen und wird von ihnen weder unterstützt noch gebilligt.

Auch zu Electronic Arts besteht keine Verbindung. „Command & Conquer“ ist eine Marke von EA und darf im Namen des Spiels nicht vorkommen.
