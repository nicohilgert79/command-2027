#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Baut fertige Pakete zum Weitergeben nach build/pakete. Läuft unter Linux und baut auch für die anderen Systeme.
#
#   ./package.sh                     alle drei
#   ./package.sh linux windows macos  nur die genannten
#   ./package.sh server              der Vermittlungsserver für Partien über das Internet, siehe docs/server.md
#
# Beim ersten Mal lädt es die Exportvorlagen von Godot (1,2 GB) und den Compiler Zig nach .tools. Mit Zig entstehen die
# Bibliotheken für Windows und macOS ohne fremden Rechner, und die für Linux läuft auch auf älteren Systemen.
set -euo pipefail
cd "$(dirname "$0")"

version=4.7.2-stable
title="Command 2027"
number=$(sed -n 's/^config\/version="\(.*\)"/\1/p' game/project.godot)
tools=$PWD/.tools/export
templates=$tools/editor_data/export_templates/${version/-/.}
out=$PWD/build/pakete

fetch() { # Datei
    [[ -f $tools/$1 ]] && return
    local url=https://github.com/godotengine/godot/releases/download/$version
    echo "Lade $1 …"
    mkdir -p "$tools"
    curl -fsSL "$url/$1" -o "$tools/$1.teil"
    curl -fsSL "$url/SHA512-SUMS.txt" -o "$tools/SHA512-SUMS.txt"
    (cd "$tools" && grep -F " $1" SHA512-SUMS.txt | sed 's/$/.teil/' | sha512sum -c -)
    mv "$tools/$1.teil" "$tools/$1"
}

prepare() {
    local editor=Godot_v${version}_linux.x86_64
    mkdir -p "$tools"
    if [[ ! -x $tools/$editor && -x .tools/$editor ]]; then
        cp ".tools/$editor" "$tools/" # von run.sh geladen
    elif [[ ! -x $tools/$editor ]]; then
        fetch "$editor.zip"
        unzip -oq "$tools/$editor.zip" -d "$tools"
    fi
    fetch "Godot_v${version}_export_templates.tpz"
    # Mit dieser Datei legt Godot Vorlagen und Einstellungen neben sich ab statt bei denen des Benutzers.
    touch "$tools/_sc_"
    if [[ ! -f $templates/macos.zip ]]; then
        mkdir -p "$templates"
        unzip -ojq "$tools/Godot_v${version}_export_templates.tpz" templates/version.txt templates/linux_release.x86_64 \
            templates/windows_release_x86_64.exe templates/macos.zip -d "$templates"
    fi
    godot=$tools/$editor
    [[ -d .tools/py/ziglang ]] || python3 -m pip install -q --target .tools/py ziglang==0.15.2 cargo-zigbuild==0.25.1
    export PATH="$PWD/.tools/py/bin:$PATH" PYTHONPATH="$PWD/.tools/py"
    export CARGO_PROFILE_RELEASE_STRIP=symbols
    # Fehlermeldungen nennen Quelldateien. Wo die auf diesem Rechner liegen, geht niemanden etwas an.
    local flags="--remap-path-prefix=$PWD=spiel --remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=cargo"
    export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS=$flags CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS=$flags
    # Platz im Kopf der Bibliothek, sonst kann Godot sie für macOS nicht signieren.
    flags+=" -C link-arg=-Wl,-headerpad,0x4000 -C link-arg=-Wl,-install_name,@rpath/librts_bridge.dylib"
    export CARGO_TARGET_X86_64_APPLE_DARWIN_RUSTFLAGS=$flags CARGO_TARGET_AARCH64_APPLE_DARWIN_RUSTFLAGS=$flags
    export MACOSX_DEPLOYMENT_TARGET=11.0
}

library() { # Ziel, Ordner darunter, Datei, wie sie im Export heißt
    cargo zigbuild --release -p rts-bridge --target "$1"
    mkdir -p target/export
    cp "target/$2/release/$3" "target/export/$3"
}

export_for() { # Vorlage, Datei, Protokollname
    rm -rf "$out/$3"
    mkdir -p "$out/$3"
    # Godot meldet Fehler beim Export nur im Text.
    "$godot" --headless --path game --export-release "$1" "$out/$3/$2" 2>&1 | tee "$out/$3.log" | grep -E '^(ERROR|SCRIPT ERROR)' && exit 1
    [[ -s "$out/$3/$2" ]]
}

notices() {
    "$godot" --headless --path game --script res://tools/notices.gd -- "$out/LIZENZEN-DRITTER.txt" >/dev/null 2>&1
    {
        printf '\n\nRUST-BIBLIOTHEKEN\n\n'
        cargo metadata --format-version 1 --locked | python3 -c '
import json, sys
for p in json.load(sys.stdin)["packages"]:
    if p["source"]:
        print(p["name"], p["version"] + ":", p["license"], p["repository"] or "")
'
    } >>"$out/LIZENZEN-DRITTER.txt"
}

papers() { # Ordner
    cp "$out/LIZENZEN-DRITTER.txt" "$1/"
    cp LICENSE "$1/LIZENZ.txt"
    cp game/assets/QUELLEN.md "$1/QUELLEN.txt"
    cp game/assets/voices/LIZENZ.md "$1/LIZENZ-STIMMEN.txt"
    cp docs/liesmich.txt "$1/LIESMICH.txt"
}

pack() { # System
    local name="Command-2027-$number-$1"
    rm -f "$out/$name.zip"
    (cd "$out/$1" && zip -qr -y "../$name.zip" .)
    echo "Fertig: build/pakete/$name.zip ($(du -h "$out/$name.zip" | cut -f1))"
}

# Ein Programm ohne jede Bibliothek, das auf jedem Linux läuft.
server() {
    local folder=command2027-server
    rm -rf "${out:?}/$folder"
    mkdir -p "$out/$folder"
    for machine in x86_64 aarch64; do
        rustup target add $machine-unknown-linux-musl
        cargo zigbuild --release -p rts-relay --target $machine-unknown-linux-musl
        cp target/$machine-unknown-linux-musl/release/rts-relay "$out/$folder/rts-relay-$machine"
    done
    cp crates/relay/server/* "$out/$folder/"
    cp LICENSE "$out/$folder/LIZENZ.txt"
    cp docs/server.md "$out/$folder/ANLEITUNG.md"
    local name="Command-2027-$number-server.tar.gz"
    tar czf "$out/$name" --owner=0 --group=0 --numeric-owner -C "$out" "$folder"
    echo "Fertig: build/pakete/$name ($(du -h "$out/$name" | cut -f1))"
}

prepare
if [[ $* == server ]]; then
    server
    exit
fi
mkdir -p "$out" game/.godot
echo "res://rts_bridge.gdextension" >game/.godot/extension_list.cfg
# Die Bibliothek für dieses System lädt der Editor selbst, um das Projekt zu verstehen.
env -u CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS cargo build -q -p rts-bridge
"$godot" --headless --path game --import >/dev/null 2>&1

notices

[[ $# -gt 0 ]] || set -- linux windows macos
for system in "$@"; do
    case $system in
        linux)
            library x86_64-unknown-linux-gnu.2.28 x86_64-unknown-linux-gnu librts_bridge.so
            export_for Linux "$title.x86_64" linux
            ;;
        windows)
            rustup target add x86_64-pc-windows-gnu
            library x86_64-pc-windows-gnu x86_64-pc-windows-gnu rts_bridge.dll
            export_for Windows "$title.exe" windows
            ;;
        macos)
            rustup target add x86_64-apple-darwin aarch64-apple-darwin
            library universal2-apple-darwin universal2-apple-darwin librts_bridge.dylib
            export_for macOS "$title.zip" macos
            (cd "$out/macos" && unzip -oq "$title.zip" && rm "$title.zip")
            ;;
        server)
            server
            continue
            ;;
        *)
            echo "Aufruf: ./package.sh [linux] [windows] [macos] [server]" >&2
            exit 2
            ;;
    esac
    papers "$out/$system"
    pack "$system"
done
