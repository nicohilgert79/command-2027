#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Baut und startet das Spiel. Läuft unter Linux, macOS und in der Git-Bash unter Windows.
#
#   ./run.sh          spielen
#   ./run.sh editor   Projekt im Godot-Editor öffnen
#   ./run.sh test     alle Tests: Simulation und Spiel ohne Fenster
#
# Eine eigene Godot-Installation lässt sich mit GODOT=/pfad/zu/godot vorgeben.
set -euo pipefail
cd "$(dirname "$0")"

version=4.7.2-stable

fetch_godot() {
    local asset binary
    case "$(uname -s)" in
        Linux) asset=linux.x86_64 binary=Godot_v${version}_linux.x86_64 ;;
        Darwin) asset=macos.universal binary=Godot.app/Contents/MacOS/Godot ;;
        *) asset=win64.exe binary=Godot_v${version}_win64_console.exe ;;
    esac
    godot=.tools/$binary
    [[ -x $godot ]] && return

    local zip=Godot_v${version}_${asset}.zip
    local url=https://github.com/godotengine/godot/releases/download/$version
    echo "Lade Godot $version …"
    mkdir -p .tools
    curl -fsSL "$url/$zip" -o ".tools/$zip"
    curl -fsSL "$url/SHA512-SUMS.txt" -o .tools/SHA512-SUMS.txt
    local check="sha512sum"
    command -v sha512sum >/dev/null || check="shasum -a 512"
    (cd .tools && grep -F " $zip" SHA512-SUMS.txt | $check -c -)
    unzip -oq ".tools/$zip" -d .tools
}

godot=${GODOT:-}
[[ -n $godot ]] || fetch_godot

cargo build -p rts-bridge

if [[ ! -f game/.godot/extension_list.cfg ]]; then
    # Godot 4.7.2 stürzt beim ersten Import ab, wenn es die Erweiterung erst dabei entdeckt.
    mkdir -p game/.godot
    echo "res://rts_bridge.gdextension" >game/.godot/extension_list.cfg
    "$godot" --headless --path game --import
fi

case "${1:-play}" in
    play) "$godot" --path game ;;
    editor) "$godot" --path game --editor ;;
    test)
        cargo test --workspace
        cargo build -p rts-relay # Der Test des Spiels startet ihn.
        "$godot" --headless --path game --script res://tests/smoke.gd
        ;;
    *)
        echo "Aufruf: ./run.sh [play|editor|test]" >&2
        exit 2
        ;;
esac
