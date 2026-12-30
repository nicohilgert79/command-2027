# Herkunft der Bilder und Klänge

Alle Texturen in `textures/` beruhen auf Material von [ambientCG](https://ambientcg.com), das unter
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) steht, also ohne Auflagen genutzt werden darf. Welche
Datei aus welcher Vorlage entsteht, steht in `art/textures.py` und `art/foliage.py`. Beide Skripte laden die Vorlagen
herunter und erzeugen die Dateien neu.

`noise.webp` ist gerechnet (`art/noise.py`), ebenso `fireball`, `puff`, `dirt` und `flame` mit einer eigenen
Gassimulation (`art/fluid`, `art/blasts.py`). Modelle, Bäume und Felsen entstehen beim Start im Code.

Das Startbild `splash.png` ist eine Aufnahme aus dem Spiel (`art/splash.gd`), abgedunkelt und beschriftet von
`art/splash.py`.

Symbole und Flaggen in `icons/` und die Mauszeiger in `cursors/` zeichnet `art/icons.py`.

Die Klänge in `sounds/` berechnet `art/sounds` aus Rauschen und Schwingungen: `cargo run --release -- ../../game/assets/sounds`.
Einzige Ausnahme ist die Haubitze (`howitzer_*.wav`). Ihre Vorlage `art/sounds/recordings/howitzer.wav` hat
[ElevenLabs](https://elevenlabs.io) nach einer Beschreibung erzeugt. Für sie gilt `voices/LIZENZ.md`, nicht die GPL.

Die Titelmusik `music/theme.ogg` ist [War Theme](https://opengameart.org/content/war-theme) von Spring Spring (2018), unverändert
übernommen von OpenGameArt. Sie steht unter [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

Die Schrift in `fonts/` ist [Barlow Semi Condensed](https://github.com/jpt/barlow) von The Barlow Project Authors unter der
SIL Open Font License 1.1, deren Text in `fonts/OFL.txt` steht.
