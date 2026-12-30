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
    if command -v unzip >/dev/null; then
        unzip -oq ".tools/$zip" -d .tools
    else # Der Git-Bash fehlt unzip, dafür liest das tar von Windows auch ZIP-Dateien.
        "$(cygpath "$SYSTEMROOT")/System32/tar.exe" -xf ".tools/$zip" -C .tools
    fi
}

godot=${GODOT:-}
[[ -n $godot ]] || fetch_godot

# Spielt alle Teile von smoke.gd, jeden in einem eigenen Prozess und mehrere nebeneinander: Das geht schneller,
# und keiner findet vor, was ein anderer hinterlassen hat. Zeigt nur, was schiefging.
test_game() {
    local logs jobs parts part failed=0
    logs=$(mktemp -d)
    jobs=$(($(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4) / 2))
    parts=$(sed -n 's/^const PARTS.*= \[\(.*\)\]$/\1/p' game/tests/smoke.gd | tr -d '" ' | tr ',' '\n')
    export godot logs
    # shellcheck disable=SC2016 # Die innere Shell setzt die Namen ein.
    echo "$parts" | xargs -P "$((jobs > 1 ? jobs : 1))" -I{} bash -c \
        '"$godot" --headless --path game --script res://tests/smoke.gd -- {} >"$logs/{}" 2>&1 && touch "$logs/{}.done"' || true
    for part in $parts; do
        # Fehler in einem Skript beenden den Test nicht von selbst.
        if [[ -f $logs/$part.done ]] && ! grep -q "SCRIPT ERROR" "$logs/$part"; then
            echo "ok     $part ($(grep -c '^ok' "$logs/$part") Prüfungen)"
        else
            failed=1
            echo "FEHLER $part"
            grep -A 6 -E "^FEHLER|SCRIPT ERROR" "$logs/$part" | head -n 60 || tail -n 20 "$logs/$part"
        fi
    done
    rm -r "$logs"
    return $failed
}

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
        test_game
        ;;
    *)
        echo "Aufruf: ./run.sh [play|editor|test]" >&2
        exit 2
        ;;
esac
