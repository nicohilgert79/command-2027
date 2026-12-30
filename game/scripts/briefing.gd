# SPDX-License-Identifier: GPL-3.0-or-later
class_name Briefing
extends RefCounted
## Kurze Texte für den Spieler: wofür eine Einheit, ein Gebäude oder eine Fraktion gut ist.

## Je Rolle (`category` in `RtsSimulation.unit_types`), wogegen sie stark und wogegen schwach ist.
const ROLES: Dictionary[String, Dictionary] = {
	"engineer": {good = "Errichtet und repariert Gebäude.", bad = "Unbewaffnet."},
	"supply_truck": {good = "Holt Nachschub von den Lagern.", bad = "Unbewaffnet und ungeschützt."},
	"main_battle_tank": {good = "Fahrzeuge aller Art und Schützengruppen.", bad = "Panzerabwehrtrupps, Hubschrauber, Jagdbomber."},
	"infantry_fighting_vehicle": {good = "Schützengruppen und Hubschrauber. Sieht weit.", bad = "Kampfpanzer, Panzerabwehrtrupps."},
	"artillery": {good = "Gebäude und Gruppen aus 150 m. Braucht jemanden, der das Ziel sieht.", bad = "Alles, was nah herankommt."},
	"air_defence": {good = "Flugzeuge, Hubschrauber und Drohnen.", bad = "Alles am Boden, dort ist sie wehrlos."},
	"infantry": {good = "Andere Trupps. Billig und schnell ausgebildet.", bad = "Panzer aller Art, Artillerie."},
	"anti_tank_team": {good = "Panzer aller Art, auch auf große Entfernung.", bad = "Schützengruppen, Hubschrauber."},
	"scout_vehicle": {good = "Leichte Fahrzeuge und Trupps. Sieht weit, entdeckt Minen und ist getarnt, sobald er steht.", bad = "Alles mit einer größeren Kanone."},
	"counter_battery_radar": {good = "Zeigt gegnerische Haubitzen, die im Umkreis feuern, auch im Nebel.", bad = "Unbewaffnet. Arbeitet nur im Stand."},
	"jammer": {good = "Gegnerische Drohnen im Umkreis sehen nichts, Drohnenschläge gehen daneben.", bad = "Unbewaffnet. Arbeitet nur im Stand, und wer sendet, wird entdeckt."},
	"drone_team": {good = "Schickt im Stand eine kleine Drohne hoch und sieht damit weit.", bad = "Fast wehrlos. Unterwegs und gestört sieht er kaum etwas."},
	"attack_drone_team": {good = "Fahrzeuge aller Art aus 130 m. Drohnen fliegen über Häuser und Felsen hinweg. Braucht jemanden, der das Ziel sieht.", bad = "Alles, was nah herankommt, Störsender, Flugabwehr. Steht still, solange er eine Drohne steuert."},
	"attack_helicopter": {good = "Panzer, Haubitzen, Panzerabwehrtrupps. Fliegt über alles hinweg.", bad = "Flugabwehr, Schützenpanzer."},
	"combat_drone": {good = "Fahrzeuge und Gebäude. Sieht weit und fliegt lange.", bad = "Flugabwehr aller Art, langsam und verletzlich."},
	"fighter": {good = "Alles, was fliegt. Startet von selbst, wenn sich ein fremdes Fluggerät dem Horst nähert.", bad = "Flugabwehr. Erreicht nichts am Boden und ist dort selbst leichte Beute."},
	"strike_aircraft": {good = "Gebäude, Panzer und Haubitzen. In Sekunden am Ziel, ein Anflug richtet schweren Schaden an.", bad = "Flugabwehr, Jagdflugzeuge. Fliegt nach wenigen Schuss heim und steht dort ungeschützt."},
	"cargo_plane": {good = "Wirft Nachschub über einer Abwurfzone ab.", bad = "Unbewaffnet, leichte Beute der Flugabwehr."},
	"recon_drone": {good = "Sieht am weitesten und lenkt die Artillerie.", bad = "Unbewaffnet, leichte Beute der Flugabwehr."},
}

## Je Gebäude (`id` in `structures.ron`).
const STRUCTURES: Dictionary[String, String] = {
	"headquarters": "Stellt Pionierfahrzeuge her und liefert etwas Strom.",
	"supply_centre": "Hier laden Transporter ab. Ein Transporter ist dabei. Baue es in die Nähe eines Lagers.",
	"power_plant": "Erzeugt Strom. Fehlt welcher, arbeiten alle Werke langsamer.",
	"vehicle_factory": "Stellt Panzer, Spähwagen, Haubitzen, Flugabwehr, Radare und Störsender her.",
	"barracks": "Bildet Schützengruppen, Panzerabwehrtrupps und Trupps mit Drohnen aus. Als Ausbau gibt es ein Lazarett oder einen Übungsplatz.",
	"airfield": "Stellt Kampfhubschrauber und Drohnen bereit. Auf drei Landeplätzen werden Hubschrauber und Kampfdrohnen instand gesetzt, nur dort und nicht in der Luft. Am Boden halten sie wenig aus. Geht er verloren, sind sie es auch.",
	"airbase": "Heimat für Jagdflugzeuge und Jagdbomber. Sie fliegen von hier zum Ziel und kehren zum Beladen zurück. Geht er verloren, sind auch die Flugzeuge darauf verloren.",
	"workshop": "Setzt Fahrzeuge in der Nähe instand, sobald sie zehn Sekunden nicht getroffen wurden. Hubschrauber und Kampfdrohnen landen dafür auf dem Heeresflugplatz. Ruht bei Strommangel.",
	"research_centre": "Ohne Forschungszentrum bleibt es bei der ersten Stufe jedes Entwicklungswegs. Geht es verloren, behältst du, was du schon erforscht hast.",
	"anti_tank_post": "Hält Fahrzeuge aller Art auf. Braucht keinen Strom.",
	"air_defence_post": "Schützt vor allem, was fliegt. Schweigt bei Strommangel.",
	"oil_derrick": "Fördert auf einem Ölfeld Nachschub, ganz ohne Transporter. Eine Pipeline zum Nachschubzentrum steigert die Menge.",
	"drop_zone": "Hier werfen Transportflugzeuge Nachschub ab. Schießt der Gegner sie vorher ab, kommt nichts an.",
	"trench": "Mit gedrückter Maustaste ziehen. Trupps darin sind schwer zu treffen und bleiben unentdeckt, auch wenn sie gehen. Gegen Drohnen schützt er weniger. Endet er an einem Bunker, gehen Trupps gedeckt hinein und heraus.",
	"barrier": "Mit gedrückter Maustaste ziehen. Fahrzeuge müssen außen herum, Trupps gehen hindurch. Wege lassen sich nie ganz verschließen.",
	"bunker": "Ein Trupp besetzt ihn mit einem Rechtsklick, schießt heraus und dabei weiter als sonst. Fällt der Bunker, kommt der Trupp angeschlagen heraus.",
	"decoy_tank": "Ein aufblasbarer Panzer, der aus der Ferne echt aussieht. Der Gegner schießt darauf, bis er ganz nahe herankommt. Der erste Treffer lässt die Luft heraus. Baust du später an der Stelle, räumt der Pionier sie weg.",
	"minefield": "Der Gegner sieht die Minen nicht, bis ein Fahrzeug darauffährt, ein Pionier davorsteht oder eine Aufklärungsdrohne sie entdeckt. Trupps lösen sie nicht aus. Pioniere räumen fremde Felder.",
	"clearing": "Mit gedrückter Maustaste durch einen Wald ziehen. Pioniere fällen eine Gasse, durch die Fahrzeuge schnell vorankommen. Kostet nur Zeit. Der Wald wächst nicht nach, auch die Tarnung ist dort weg.",
	"pipeline": "Verbindet einen Förderturm mit dem Nachschubzentrum.",
}
## Je Ausbau, was er ist und wann er sich lohnt.
const ANNEXES: Dictionary[String, String] = {
	"radar": "Ein großes Rundsuchradar auf dem Dach. Gut gegen Hubschrauber und Drohnen, denn deine Flugabwehr sieht sie früher kommen.",
	"command_post": "Eine Zelle mit eigenen Funkstrecken zu den Fernwaffen. Lohnt sich, sobald du über Schläge aus der Ferne verfügst.",
	"loading_dock": "Zwei weitere Tore mit Rampe. Transporter sind in der halben Zeit entladen, und es geht weniger verloren.",
	"hardened_store": "Eine Schale aus Beton und Splitterschutzwände. Für vorgeschobene Zentren, die unter Beschuss liegen.",
	"second_unit": "Drei Gasmotoren in Containern. Günstiger als ein weiteres Kraftwerk und ohne neuen Bauplatz.",
	"backup": "Dieselaggregate und Batterien. Fällt ein Kraftwerk aus, bleiben Flugabwehr, Radare und Werkstätten in Betrieb. Die Werke laufen trotzdem langsamer.",
	"assembly_line": "Eine zweite Fertigungsstraße über dem Hallendach. Lohnt sich, wenn mehr Nachschub hereinkommt, als ein Werk verbauen kann.",
	"pad_hangar": "Splitterschutzwände zwischen den Landeplätzen und ein Schutzbau aus Beton. Trifft es den Flugplatz, kommen die Maschinen davon.",
	"pad_service": "Kran, Tankanlage und Ersatzteile gleich neben den Landeplätzen.",
	"hangar": "Schutzbauten aus Beton über den Stellplätzen. Trifft es den Horst, kommen die Flugzeuge davon.",
	"service_hall": "Portalkran über den Stellplätzen, dazu Tankleitungen und ein Lager für Bewaffnung.",
	"armour_shop": "Hier bekommt jedes neue Fahrzeug zusätzliche Panzerplatten. Was schon draußen ist, bleibt, wie es war.",
	"hospital": "Ein Feldlazarett auf dem Verbindungsbau. Gefallene Soldaten eines Trupps kehren zurück, bei Strommangel ruht es.",
	"training_ground": "Kletterturm, Seile und Scheibenstand. Ausgebildete Trupps laden schneller nach und treffen besser.",
}

## Je ziviles Gebäude (`id` in `landmarks.ron`).
const LANDMARKS: Dictionary[String, Dictionary] = {
	"hospital": {icon = preload("res://assets/icons/care.svg"), text = "Verwundete werden hier versorgt, auch ohne Lazarett in der Basis. Gut für Trupps, die weit vorne kämpfen."},
	"radio_tower": {icon = preload("res://assets/icons/radio.svg"), text = "Von oben überblickt man die halbe Gegend, und die Richtfunkstrecken verraten jedes Fluggerät."},
	"refinery": {icon = preload("res://assets/icons/refinery.svg"), text = "Liefert laufend Treibstoff, der als Nachschub zählt, ganz ohne Transporter und Ölfeld."},
	"station": {icon = preload("res://assets/icons/train.svg"), text = "Alle zwei Minuten kommt ein Zug mit Nachschub. Er entlädt für den, der den Bahnhof in diesem Augenblick hält."},
}

## Je Fraktion in der Reihenfolge von `RtsSimulation.faction_names`: Flagge und Eigenart.
const FACTIONS: Array[Dictionary] = [
	{flag = preload("res://assets/icons/flag_usa.svg"), text = "Der widerstandsfähigste Kampfpanzer zu Beginn."},
	{flag = preload("res://assets/icons/flag_europe.svg"), text = "Genaue Kanonen, zäher Schützenpanzer."},
	{flag = preload("res://assets/icons/flag_china.svg"), text = "Schnellster Panzer, streut aber stärker."},
	{flag = preload("res://assets/icons/flag_russia.svg"), text = "Günstig, schnell gebaut, streut aber stärker."},
	{flag = preload("res://assets/icons/flag_ukraine.svg"), text = "Beginnt mit altem Gerät und rüstet auf westliches um."},
]


## Was ein Bauplatz im Wald an Zeit kostet. Mehrere Pioniere teilen sich die Arbeit.
static func of_felling(trees: int) -> String:
	return "%s roden: %d s für einen Pionier" % ["1 Waldfeld" if trees == 1 else "%d Waldfelder" % trees, roundi(trees * RtsSimulation.felling_time())]


## Hinweis zu einer Einheit in BBCode.
static func of_unit(type: Dictionary) -> String:
	var text := "[b]%s[/b]\n[color=#a9b5a6]%s · %d s[/color]" % [type.name, type.role, type.seconds]
	var notes := ROLES[type.category]
	text += "\n\n[color=#9fd08a]%s[/color] %s" % ["Stark gegen:" if type.armed else "Aufgabe:", notes.good]
	text += "\n[color=#e59a7f]%s[/color] %s" % ["Vorsicht vor:" if type.armed else "Schwäche:", notes.bad]
	if type.armed:
		text += "\n\n%s, Reichweite %d m" % [type.weapon, type.range]
	if type.payload:
		text += "\nSchuss für einen Einsatz: %d, danach %d s Beladen. Braucht einen Stellplatz." % [type.payload, type.rearm_seconds]
	if type.drones:
		text += "\nHat %d Drohnen dabei und baut im Stand alle %d s eine neue." % [type.drones, type.assembly_seconds]
	if type.seats:
		text += "\nNimmt einen Trupp mit."
	var gear := of_gear(type)
	if gear:
		text += "\n%s." % ". ".join(gear)
	return text + "\n[color=#a9b5a6]Vorbild: %s[/color]" % type.armament


## Was das Gerät eines Aufklärers leistet, je Fähigkeit ein Satz.
static func of_gear(type: Dictionary) -> PackedStringArray:
	var gear := PackedStringArray()
	if type.radar > 0.0:
		gear.append("Ortet im Umkreis von %d m" % roundi(type.radar))
	if type.jamming > 0.0:
		gear.append("Stört im Umkreis von %d m" % roundi(type.jamming))
	if type.blind_sight > 0.0:
		gear.append("Sieht mit der Drohne %d m, ohne sie %d m" % [roundi(type.sight), roundi(type.blind_sight)])
	return gear


## Hinweis zu einem Schlag aus der Ferne in BBCode.
static func of_strike(weapon: Dictionary) -> String:
	var shots := "%d Geschosse" % weapon.burst if weapon.burst > 1 else "Ein Geschoss"
	@warning_ignore("integer_division")
	return "%s, Wirkung im Umkreis von %d m, alle %d:%02d min" % [shots, maxi(roundi(weapon.splash), 1), weapon.seconds / 60, weapon.seconds % 60]


## Hinweis zu einem Gebäude in BBCode.
static func of_structure(type: Dictionary) -> String:
	var facts := build_time(type)
	if type.power:
		facts += " · %s %d Strom" % ["erzeugt" if type.power > 0 else "braucht", absi(type.power)]
	if type.mine_count:
		facts += " · %d Minen" % type.mine_count
	if type.stands:
		facts += " · %d Stellplätze" % type.stands
	if type.pads:
		facts += " · %d Landeplätze" % type.pads
	if type.limit:
		facts += " · höchstens %d" % type.limit
	var text := "[b]%s[/b]\n[color=#a9b5a6]%s[/color]\n\n%s" % [type.name, facts, STRUCTURES[type.id]]
	if type.income:
		text += "\n\n[color=#9fd08a]Ertrag:[/color] %s Nachschub/min, mit Pipeline %s/min" % [Hud.format_number(type.income), Hud.format_number(type.piped_income)]
	if type.airdrop:
		text += "\n\n[color=#9fd08a]Ertrag:[/color] %s Nachschub alle %s min" % [Hud.format_number(type.airdrop), clock(type.airdrop_seconds)]
	return text


## Bauzeit eines Bauwerks. Bei Linien gilt sie je Stück, bei Schneisen je Waldfeld.
static func build_time(type: Dictionary) -> String:
	if type.form == "clearing":
		return "%s s je Waldfeld" % ("%.1f" % RtsSimulation.felling_time()).replace(".", ",")
	return "%d s%s" % [type.seconds, " je Stück" if type.is_line else ""]


## Hinweis zu einer Forschung in BBCode, mit dem Gerät dieser Nation.
static func of_project(project: Dictionary, faction: int) -> String:
	var gear: Dictionary = project.gear[faction]
	return "[b]%s[/b]\n[color=#a9b5a6]Forschung · %d s[/color]\n\n%s\n\n[color=#a9b5a6]Gerät: %s, %s[/color]" % [
		project.name, project.seconds, project.text, gear.name, gear.armament]


## Hinweis zum Ausbau eines Gebäudes in BBCode.
static func of_annex(annex: Dictionary) -> String:
	var facts := "Ausbau · %d s" % annex.seconds
	if annex.power < 0:
		facts += " · braucht %d Strom" % -annex.power
	var gains := ", ".join(of_perks(annex))
	return "[b]%s[/b]\n[color=#a9b5a6]%s[/color]\n\n%s\n\n[color=#9fd08a]Wirkung:[/color] %s. Entsteht ohne Pionier." % [annex.name, facts, ANNEXES[annex.id], gains]


## Was ein Ausbau bringt, je Wirkung ein Stück eines Satzes
static func of_perks(annex: Dictionary) -> PackedStringArray:
	var gains := PackedStringArray()
	if annex.power > 0:
		gains.append("%d Strom mehr" % annex.power)
	if annex.lines:
		gains.append("%d Aufträge zugleich" % (annex.lines + 1))
	if annex.plating:
		gains.append("neue Fahrzeuge nehmen %d %% weniger Schaden" % annex.plating)
	if annex.rank:
		gains.append("neue Trupps beginnen mit Rang %d" % annex.rank)
	if annex.backup:
		gains.append("Stellungen, Radare und Werkstätten arbeiten auch bei Strommangel")
	if annex.haul:
		gains.append("jede Lieferung bringt %d %% mehr" % annex.haul)
	if annex.hardening:
		gains.append("das Gebäude nimmt %d %% weniger Schaden" % annex.hardening)
	if annex.sight:
		gains.append("%d m Sicht" % annex.sight)
	if annex.air_watch:
		gains.append("zeigt Fluggeräte im Umkreis von %d m" % annex.air_watch)
	if annex.strike_haste:
		gains.append("Schläge laden %d %% schneller" % annex.strike_haste)
	if annex.cover:
		gains.append("Maschinen am Boden nehmen %d %% weniger Schaden und überstehen angeschlagen, wenn der Platz zerstört wird" % annex.cover)
	if annex.service:
		gains.append("Maschinen am Boden sind %d %% schneller beladen und instand gesetzt" % annex.service)
	if annex.care_radius > 0.0:
		var help := of_care(annex)
		gains.append(help.left(1).to_lower() + help.substr(1))
	return gains


## Was der Besitzer eines zivilen Gebäudes davon hat, in einem Satz ohne Punkt
static func of_landmark(type: Dictionary) -> String:
	if type.supplies:
		return "%s Nachschub alle %s" % [Hud.format_number(type.supplies), "%d s" % type.every if type.every < 60 else clock(type.every) + " min"]
	if type.care_radius > 0.0:
		return of_care(type)
	return "%d m Sicht, zeigt Fluggeräte im Umkreis von %d m" % [type.sight, roundi(type.air_watch)]


## Wem eine Werkstatt oder ein Lazarett hilft und wie weit das reicht.
static func of_care(care: Dictionary) -> String:
	var help := "Behandelt Trupps im Umkreis von %d m" if care.care_patients == "squads" else "Setzt Fahrzeuge im Umkreis von %d m instand"
	return help % care.care_radius


## Sekunden als Minuten und Sekunden.
static func clock(seconds: int) -> String:
	@warning_ignore("integer_division")
	return "%d:%02d" % [seconds / 60, seconds % 60]
