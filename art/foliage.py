#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Setzt aus einzelnen fotografierten Blättern (ambientCG, CC0) Zweige und Grasbüschel zusammen.

Ergebnis in game/assets/textures: leaves.webp, needles.webp, tuft.webp und frond.webp.
Aufruf: python3 art/foliage.py ORDNER_FÜR_DOWNLOADS      (braucht Pillow)
"""
import concurrent.futures
import io
import math
import pathlib
import random
import sys

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from textures import TARGET, fetch

SIZE = 1024


def cutouts(asset, cache):
    """Alle Blätter eines Atlas als einzelne Bilder mit Alphakanal."""
    archive = fetch(asset, cache)
    color = Image.open(io.BytesIO(archive.read(f"{asset}_1K-JPG_Color.jpg"))).convert("RGB")
    alpha = Image.open(io.BytesIO(archive.read(f"{asset}_1K-JPG_Opacity.jpg"))).convert("L")
    color.putalpha(alpha)
    small = alpha.resize((alpha.width // 8, alpha.height // 8), Image.BOX).point(lambda v: 255 if v > 24 else 0)
    pieces = []
    while box := small.getbbox():
        # Von einem gesetzten Punkt aus die zusammenhängende Fläche füllen
        row = small.crop((0, box[1], small.width, box[1] + 1))
        ImageDraw.floodfill(small, (row.getbbox()[0], box[1]), 128)
        found = small.point(lambda v: 255 if v == 128 else 0)
        x0, y0, x1, y1 = found.getbbox()
        small = small.point(lambda v: 255 if v == 255 else 0)
        if (x1 - x0) * (y1 - y0) < 20:
            continue
        mask = found.filter(ImageFilter.MaxFilter(3)).resize(alpha.size, Image.NEAREST)
        piece = color.copy()
        piece.putalpha(ImageChops.multiply(alpha, mask))
        pieces.append(piece.crop((x0 * 8 - 8, y0 * 8 - 8, x1 * 8 + 8, y1 * 8 + 8)))
    return pieces


def put(sheet, piece, foot, length, angle, light):
    """Setzt ein Blatt mit dem Stiel an `foot`. In `piece` zeigt es nach oben, `angle` dreht es."""
    scale = length / piece.height
    piece = piece.resize((max(1, int(piece.width * scale)), max(1, int(length))), Image.LANCZOS)
    alpha = piece.getchannel("A")
    piece = ImageEnhance.Brightness(piece.convert("RGB")).enhance(light)
    piece.putalpha(alpha)
    room = Image.new("RGBA", (int(length * 2.4),) * 2)
    middle = room.width // 2
    room.paste(piece, (middle - piece.width // 2, middle - piece.height))
    room = room.rotate(-angle, Image.BICUBIC)
    sheet.alpha_composite(room, (int(foot[0] - middle + SIZE), int(foot[1] - middle + SIZE)))


def canvas():
    # Rundherum Platz, damit Blätter über den Rand ragen dürfen
    return Image.new("RGBA", (SIZE * 3, SIZE * 3))


def save(sheet, name, size=512):
    sheet = sheet.crop((SIZE, SIZE, SIZE * 2, SIZE * 2)).resize((size, size), Image.LANCZOS)
    alpha = sheet.getchannel("A")
    # Durchsichtige Stellen bekommen die Farbe der Umgebung, sonst entstehen dunkle Säume.
    filled = Image.new("RGB", sheet.size, sheet.convert("RGBA").resize((1, 1), Image.BOX).convert("RGB").getpixel((0, 0)))
    for radius in (64, 24, 8, 3, 1):
        blurred = sheet.filter(ImageFilter.BoxBlur(radius))
        weight = blurred.getchannel("A").point(lambda v: 255 if v > 6 else 0)
        filled.paste(blurred.convert("RGB"), (0, 0), weight)
    filled.paste(sheet.convert("RGB"), (0, 0), alpha)
    filled.putalpha(alpha)
    filled.save(TARGET / f"{name}.webp", quality=90, alpha_quality=90, exact=True, method=6)
    print(name)


def leaves(cache):
    pieces = cutouts("LeafSet024", cache)
    sheet, draw_random = canvas(), random.Random(3)
    draw = ImageDraw.Draw(sheet)
    twigs = [(math.radians(a), draw_random.uniform(0.3, 0.46) * SIZE) for a in range(0, 360, 30)]
    middle = SIZE * 1.5
    for angle, length in twigs:
        draw.line([middle, middle, middle + math.sin(angle) * length, middle - math.cos(angle) * length],
                  fill=(62, 50, 36, 255), width=7)
    for layer in range(5):
        for angle, length in twigs:
            for _ in range(6):
                along = draw_random.uniform(0.15, 1.0) * length
                foot = (SIZE / 2 + math.sin(angle) * along, SIZE / 2 - math.cos(angle) * along)
                put(sheet, draw_random.choice(pieces), foot, draw_random.uniform(0.09, 0.14) * SIZE,
                    math.degrees(angle) + draw_random.uniform(-80, 80), 0.45 + layer * 0.14 + draw_random.uniform(-0.05, 0.05))
    save(sheet, "leaves")


def needles(cache):
    pieces = [piece.rotate(-90, expand=True) for piece in cutouts("LeafSet019", cache)]
    sheet, draw_random = canvas(), random.Random(5)
    draw = ImageDraw.Draw(sheet)
    # Ein Ast von unten nach oben, an dem nach beiden Seiten Zweige hängen
    draw.line([SIZE * 1.5, SIZE * 2, SIZE * 1.5, SIZE * 1.12], fill=(58, 44, 32, 255), width=11)
    for layer in range(3):
        for i in range(15):
            along = 0.98 - i * 0.058
            reach = (0.47 - 0.26 * i / 14) * SIZE * draw_random.uniform(0.85, 1.1)
            for side in (-1, 1):
                put(sheet, draw_random.choice(pieces), (SIZE / 2, SIZE * along), reach,
                    side * draw_random.uniform(38, 62), 0.6 + layer * 0.2)
    put(sheet, pieces[0], (SIZE / 2, SIZE * 0.24), SIZE * 0.24, 0, 1.0)
    save(sheet, "needles")


def tuft(cache):
    blades = cutouts("Foliage001", cache)
    # Beim Zerlegen fallen einzelne Körner ab, nur ganze Ähren zählen.
    ears = [piece for piece in cutouts("Foliage002", cache) if piece.height > 400]
    sheet, draw_random = canvas(), random.Random(9)
    for layer in range(4):
        for _ in range(26):
            foot = (SIZE * draw_random.gauss(0.5, 0.13), SIZE * 1.01)
            lean = (foot[0] / SIZE - 0.5) * 95 + draw_random.uniform(-16, 16)
            put(sheet, draw_random.choice(blades), foot, SIZE * draw_random.uniform(0.4, 0.86), lean,
                0.6 + layer * 0.2)
    for _ in range(9):
        foot = (SIZE * draw_random.gauss(0.5, 0.12), SIZE * 1.01)
        put(sheet, draw_random.choice(ears), foot, SIZE * draw_random.uniform(0.7, 0.96),
            (foot[0] / SIZE - 0.5) * 60 + draw_random.uniform(-10, 10), 1.1)
    save(sheet, "tuft")


def frond(cache):
    """Palmwedel aus schmalen Grashalmen."""
    blades = cutouts("Foliage001", cache)[:4]
    sheet, draw_random = canvas(), random.Random(4)
    ImageDraw.Draw(sheet).line([SIZE * 1.5, SIZE * 2, SIZE * 1.5, SIZE * 1.05], fill=(120, 112, 70, 255), width=12)
    for i in range(44):
        along = 0.97 - i * 0.0205
        reach = SIZE * 0.5 * math.sin(math.pi * (0.16 + 0.76 * i / 43)) * draw_random.uniform(0.88, 1.05)
        for side in (-1, 1):
            put(sheet, draw_random.choice(blades), (SIZE / 2, SIZE * along), reach,
                side * (72 - 30 * i / 43 + draw_random.uniform(-5, 5)), draw_random.uniform(0.8, 1.15))
    save(sheet, "frond")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    downloads = pathlib.Path(sys.argv[1])
    for asset in ("LeafSet024", "LeafSet019", "Foliage001", "Foliage002"):
        fetch(asset, downloads)
    with concurrent.futures.ProcessPoolExecutor() as pool:
        for job in [pool.submit(make, downloads) for make in (leaves, needles, tuft, frond)]:
            job.result()
