#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Macht aus einer Aufnahme des Spiels das Startbild: dunkler, mit Titel. Die Aufnahme liefert art/splash.gd.

    python3 art/splash.py aufnahme.png game/assets/splash.png
"""

import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

FONT = Path(__file__).parent.parent / "game/assets/fonts/BarlowSemiCondensed-Bold.ttf"
TITLE = "COMMAND 2027"
# Farben der Oberfläche: Hintergrund der Fenster und Gold der Auszeichnungen
DARK = (11, 15, 14)
GOLD = (255, 214, 107)


def shade(size):
    """Wie viel vom Bild bleibt: oben und in der Mitte das meiste, zu den Rändern und nach unten immer weniger."""
    width, height = size
    mask = Image.new("L", (64, 36))
    for y in range(36):
        for x in range(64):
            across, down = abs(x - 31.5) / 31.5, y / 35
            left = 0.86 - 0.5 * across**2.2 - 0.62 * max(down - 0.45, 0) / 0.55
            mask.putpixel((x, y), round(255 * max(min(left, 1), 0.06)))
    return mask.resize((width, height), Image.Resampling.BICUBIC).filter(ImageFilter.GaussianBlur(20))


def main():
    source, target = sys.argv[1:3]
    picture = Image.open(source).convert("RGB")
    width, height = picture.size
    picture = Image.composite(picture, Image.new("RGB", picture.size, DARK), shade(picture.size))
    font = ImageFont.truetype(str(FONT), round(height * 0.135))
    draw = ImageDraw.Draw(picture)
    middle = (width / 2, height * 0.8)
    shadow = Image.new("L", picture.size)
    ImageDraw.Draw(shadow).text(middle, TITLE, 190, font, anchor="mm")
    shadow = shadow.filter(ImageFilter.GaussianBlur(height * 0.022))
    picture = ImageChops.subtract(picture, Image.merge("RGB", [shadow] * 3), 1.3)
    draw = ImageDraw.Draw(picture)
    draw.text(middle, TITLE, "white", font, anchor="mm")
    left, _, right, bottom = draw.textbbox(middle, TITLE, font, anchor="mm")
    draw.rectangle((left + 4, bottom + height * 0.022, right - 4, bottom + height * 0.026), GOLD)
    picture.save(target, optimize=True)
    print(f"{target}: {Path(target).stat().st_size // 1024} kB")


if __name__ == "__main__":
    main()
