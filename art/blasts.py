#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Rechnet die Bildfolgen für Explosionen, Rauch, Staub und Flammen und packt je 64 Bilder in eine Tafel.

Aufruf: python3 art/blasts.py ZWISCHENORDNER [SZENE …]      (braucht Rust und Pillow)
Die Kanäle erklärt art/fluid/src/main.rs.
"""
import pathlib
import subprocess
import sys

from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
TARGET = HERE.parent / "game/assets/textures"
# Szene: Gitter der Simulation, Kantenlänge eines Bilds, Bilder zum Überblenden der Schleife
SCENES = {"fireball": (160, 256, 0), "puff": (128, 128, 0), "dirt": (144, 192, 0), "flame": (128, 128, 12)}


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    work = pathlib.Path(sys.argv[1]).resolve()
    work.mkdir(parents=True, exist_ok=True)
    subprocess.run(["cargo", "build", "--release", "--target-dir", work / "target"], cwd=HERE / "fluid", check=True)
    for scene in sys.argv[2:] or SCENES:
        grid, size, blend = SCENES[scene]
        raw = work / f"{scene}.raw"
        subprocess.run([work / "target/release/fluid", scene, str(grid), raw], check=True)
        data, step = raw.read_bytes(), grid * grid * 4
        frames = [Image.frombytes("RGBA", (grid, grid), data[i : i + step]) for i in range(0, len(data), step)]
        # Die überzähligen Bilder am Ende gehen in den Anfang über, dann läuft die Schleife ohne Sprung.
        for i in range(blend):
            frames[i] = Image.blend(frames[64 + i], frames[i], (i + 1) / (blend + 1))
        sheet = Image.new("RGBA", (size * 8, size * 8))
        for i, frame in enumerate(frames[:64]):
            frame = frame.resize((size, size), Image.LANCZOS)
            sheet.paste(frame, (i % 8 * size, i // 8 * size))
        sheet.save(TARGET / f"{scene}.webp", quality=88, alpha_quality=88, exact=True, method=5)
        print(scene)


if __name__ == "__main__":
    main()
