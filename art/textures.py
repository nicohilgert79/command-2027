#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Lädt fotografierte Oberflächen von ambientCG (CC0) und packt sie für das Spiel.

Je Material entstehen zwei Dateien in game/assets/textures:
  NAME_c.webp  Farbe, im Alphakanal die Höhe
  NAME_n.webp  Normale x und y, Rauheit, im Alphakanal die Verschattung

Aufruf: python3 art/textures.py ORDNER_FÜR_DOWNLOADS [NAME …]      (braucht Pillow)
"""
import io
import pathlib
import sys
import urllib.request
import zipfile

from PIL import Image

TARGET = pathlib.Path(__file__).resolve().parent.parent / "game/assets/textures"
URL = "https://ambientcg.com/get?file={}_1K-JPG.zip"

# Name im Spiel: Kennung bei ambientCG und Kantenlänge
MATERIALS = {
    # Mitteleuropa
    "grass": ("Grass004", 1024),
    "meadow": ("Ground037", 1024),
    "soil": ("Ground106", 1024),
    "gravel": ("Ground110", 1024),
    "forest_floor": ("Ground078", 1024),
    "rock": ("Rock030", 1024),
    # Wüste
    "sand": ("Ground080", 1024),
    "dunes": ("Ground093A", 1024),
    "desert": ("Ground079S", 1024),
    "desert_gravel": ("Ground081", 1024),
    "desert_rock": ("Rock061", 1024),
    # Eis und Schnee
    "snow": ("Snow010A", 1024),
    "snow_patchy": ("Snow014", 1024),
    "snow_soil": ("Snow012", 1024),
    "ice_rock": ("Rock058", 1024),
    "road": ("Asphalt031", 1024),
    # Bauten und Fahrzeuge
    "concrete": ("Concrete036", 512),
    "slabs": ("Concrete031", 512),
    "asphalt": ("Asphalt031", 512),
    "cladding": ("CorrugatedSteel005", 512),
    "worn_metal": ("Metal038", 512),
    "scratched": ("PaintedMetal004", 512),
    "bark": ("Bark014", 512),
    # Wohnhäuser
    "tiles": ("RoofingTiles014A", 512),
    "plaster": ("Plaster001", 512),
    "siding": ("WoodSiding009", 512),
    "bricks": ("Bricks090", 512),
}


def fetch(asset, cache):
    path = cache / f"{asset}.zip"
    if not path.exists():
        request = urllib.request.Request(URL.format(asset), headers={"User-Agent": "asset-fetcher/1.0"})
        path.write_bytes(urllib.request.urlopen(request, timeout=120).read())
    return zipfile.ZipFile(path)


def layer(archive, asset, kind, size, mode, fallback):
    name = f"{asset}_1K-JPG_{kind}.jpg"
    if name not in archive.namelist():
        return Image.new(mode, (size, size), fallback)
    image = Image.open(io.BytesIO(archive.read(name)))
    if mode == "L" and image.mode.startswith("I"):
        image = image.point(lambda value: value / 256)
    return image.convert(mode).resize((size, size), Image.LANCZOS)


def pack(name, cache):
    asset, size = MATERIALS[name]
    archive = fetch(asset, cache)
    red, green, blue = layer(archive, asset, "Color", size, "RGB", 0).split()
    height = layer(archive, asset, "Displacement", size, "L", 128)
    x, y, _ = layer(archive, asset, "NormalGL", size, "RGB", (128, 128, 255)).split()
    rough = layer(archive, asset, "Roughness", size, "L", 200)
    shade = layer(archive, asset, "AmbientOcclusion", size, "L", 255)
    options = {"quality": 86, "alpha_quality": 80, "exact": True, "method": 6}
    Image.merge("RGBA", (red, green, blue, height)).save(TARGET / f"{name}_c.webp", **options)
    Image.merge("RGBA", (x, y, rough, shade)).save(TARGET / f"{name}_n.webp", **options)
    print(name, asset)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    cache = pathlib.Path(sys.argv[1])
    cache.mkdir(parents=True, exist_ok=True)
    TARGET.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[2:] or MATERIALS:
        pack(name, cache)


if __name__ == "__main__":
    main()
