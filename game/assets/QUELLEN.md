# Herkunft der Bilddateien

Alle Texturen in `textures/` beruhen auf Material von [ambientCG](https://ambientcg.com), das unter
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) steht, also ohne Auflagen genutzt werden darf. Welche
Datei aus welcher Vorlage entsteht, steht in `art/textures.py` und `art/foliage.py`. Beide Skripte laden die Vorlagen
herunter und erzeugen die Dateien neu.

`noise.webp` ist gerechnet (`art/noise.py`), ebenso `fireball`, `puff`, `dirt` und `flame` mit einer eigenen
Gassimulation (`art/fluid`, `art/blasts.py`). Modelle, Bäume und Felsen entstehen beim Start im Code.
