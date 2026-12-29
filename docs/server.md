# Vermittlungsserver

Zu Hause sitzt fast jeder hinter einem Router, der niemanden hereinlässt. Darum treffen sich Gastgeber und Gäste auf
einem Rechner, den beide erreichen. Dieser Server vergibt Raumcodes und reicht Daten weiter. Er rechnet keine Partie mit,
kennt weder Karten noch Einheiten, speichert nichts und schreibt keine Adressen mit.

Im eigenen Netz braucht ihn niemand.

## Bauen

```sh
./package.sh server
```

Das ergibt `build/pakete/Command-2027-<Version>-server.tar.gz` mit je einem Programm für x86_64 und ARM. Sie brauchen
nichts weiter, keine Bibliotheken und keine Datenbank, und laufen auf jedem Linux.

## Einrichten

Auf den Server kopieren und dort:

```sh
tar xzf Command-2027-*-server.tar.gz
cd command2027-server
sudo ./install.sh
```

Das Skript legt zwei Dateien an, `/usr/local/bin/rts-relay` und `/etc/systemd/system/command2027-relay.service`, und
startet den Dienst. Ist Port 27027 schon belegt, bricht es ab, bevor es etwas ändert. Am Webserver ändert es nichts, der
Dienst hat mit den Ports 80 und 443 nichts zu tun.

Danach muss TCP-Port 27027 von außen erreichbar sein. Mit `ufw` auf dem Server geht das so:

```sh
sudo ufw allow 27027/tcp comment 'Command 2027'
```

Bietet der Anbieter zusätzlich eine Firewall in seiner Verwaltung an, muss der Port auch dort offen sein.

Prüfen, erneuern, entfernen:

```sh
systemctl status command2027-relay
sudo ./install.sh              # noch einmal mit einem neueren Paket
sudo ./install.sh entfernen
```

Ein Neustart unterbricht laufende Partien nur kurz. Alle Spiele verbinden sich von selbst wieder, der Raumcode bleibt.

## Verbrauch und Grenzen

Gemessen mit acht Spielern auf einer großen Karte: zusammen etwa 80 KB je Sekunde oder 300 MB in der Stunde, unter 1 MB
Arbeitsspeicher und nicht einmal 1 % eines Prozessorkerns. Dazu kommen feste Grenzen:

- höchstens 100 Räume und 600 Verbindungen, 40 je Anschluss
- je Verbindung im Dauerbetrieb höchstens 64 KB je Sekunde, damit niemand den Server für anderes benutzt
- höchstens 256 MB Arbeitsspeicher und ein halber Prozessorkern, und das nur, wenn sonst niemand ihn braucht
- Der Dienst läuft unter einem eigenen Benutzer ohne Rechte und sieht weder Dateien noch andere Programme.
- Wer 20-mal einen falschen Code eingibt, wird zehn Minuten abgewiesen.

Die Verbindung ist nicht verschlüsselt. Wer sie abhört, kann das Gespräch der Runde mitlesen.

## Adresse im Spiel

Voreingestellt ist `Online.RELAY` in `game/scripts/online.gd`. Eine andere trägt jeder Spieler in der Datei
`mehrspieler.cfg` im Datenordner des Spiels unter `vermittlung` ein.
