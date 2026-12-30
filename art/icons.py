# SPDX-License-Identifier: GPL-3.0-or-later
"""Zeichnet Symbole und Flaggen der Oberfläche als SVG nach game/assets/icons.

Aufruf: python3 art/icons.py
Symbole sind weiß auf durchsichtigem Grund, das Spiel färbt sie ein. Flaggen haben das
Seitenverhältnis 3:2 und sind so vereinfacht, dass man sie auch klein erkennt. Mauszeiger liegen in
game/assets/cursors, haben Farbe und einen dunklen Rand, damit man sie auf jedem Boden sieht.
"""

import math
from pathlib import Path

OUT = Path(__file__).parent.parent / "game/assets/icons"
CURSORS = OUT.parent / "cursors"

# Auf einem Raster von 24 mal 24. L zeichnet Linien, F füllt.
SYMBOLS = {
    "supplies": [("L", "M3 8 12 3.5 21 8v9L12 21.5 3 17zM3 8l9 4.5L21 8M12 12.5v9M7.5 5.8l9 4.4v3.3")],
    "power": [("F", "M13.5 2 5 13.5h5.5L9 22l9.5-12.5h-6z")],
    "time": [("L", "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 7.2V12l3.4 2.4")],
    "units": [("F", "M8 4.2a2.8 2.8 0 1 1 0 5.6 2.8 2.8 0 0 1 0-5.6zM2.5 19c0-4.600 2.200-7 5.500-7s5.500 2.400 5.500 7zM16.200 5.400a2.400 2.400 0 1 1 0 4.800 2.400 2.400 0 0 1 0-4.800zM14.600 12.300c4.200-.900 6.900 1.700 6.900 6.700h-6c0-2.800-.300-4.900-.900-6.700z")],
    "attack": [("L", "M12 5.200a6.800 6.800 0 1 0 0 13.600 6.800 6.800 0 0 0 0-13.600zM12 2v5M12 17v5M2 12h5M17 12h5"), ("F", "M12 10.600a1.400 1.400 0 1 0 0 2.800 1.400 1.400 0 0 0 0-2.800z")],
    "stop": [("L", "M8.300 3h7.400L21 8.300v7.400L15.700 21H8.300L3 15.700V8.300zM8 12h8")],
    "hold": [("L", "M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"), ("F", "M12 8.400a3.600 3.600 0 1 0 0 7.200 3.600 3.600 0 0 0 0-7.200z")],
    "hold_fire": [("L", "M12 4.800a7.200 7.200 0 1 0 0 14.400 7.200 7.200 0 0 0 0-14.400zM6.900 6.900l10.200 10.200M12 2v2.800M12 19.200V22M2 12h2.800M19.200 12H22")],
    "patrol": [("L", "M4 10.500A8.300 8.300 0 0 1 18.600 7.200M19.300 3v4.600h-4.600M20 13.500A8.300 8.300 0 0 1 5.400 16.800M4.700 21v-4.600h4.600")],
    "escort": [("L", "M12 2.800l7.600 2.800v5.800c0 4.700-3.100 8-7.600 9.800-4.500-1.800-7.600-5.100-7.600-9.800V5.600z"), ("F", "M12 8.200a3 3 0 1 0 0 6 3 3 0 0 0 0-6z")],
    "smoke": [("L", "M5 19.500h13M7.200 15.500a3.700 3.700 0 0 1-.6-7.300 5 5 0 0 1 9.500-1.200 4.300 4.300 0 0 1 .7 8.500z")],
    "decoy": [("L", "M4 16.500h16M6 16.500v-3.500h11v3.500M9 13v-3h5v3M14 11.500h6M4.500 20.500l2-1.500 2 1.500 2-1.500 2 1.500 2-1.500 2 1.500 2-1.500")],
    "camouflage": [("L", "M2.800 18.500C5 9 9 5 12 5s7 4 9.200 13.500zM8 8.300l8 10.200M16 8.300L8 18.500M12 5v13.500")],
    "drone_cage": [("L", "M4 19.500h16M5.500 19.500v-4.500h13v4.500M7 15V6.500M17 15V6.500M4.500 6.500h15M10.300 6.500v4M13.700 6.500v4M7 10.500h10")],
    "countermeasures": [("L", "M12 3v4M12 7l-4.500 3h9zM8.500 13l-2 2.500M15.500 13l2 2.500M12 13v3M5 18l-1.500 2M19 18l1.500 2M9.500 18.500L9 21M14.500 18.500L15 21")],
    "vests": [("L", "M8 3.500v3.500c0 2-2.500 2.500-2.500 5v8.500h13V12c0-2.500-2.500-3-2.500-5V3.500M8 3.500c.5 3 7.500 3 8 0M9 12.500h6v4.500H9z")],
    "night_vision": [("L", "M9 5v5M15 5v5M4 5.500h16M7 10h4v8.500H7zM13 10h4v8.500h-4z"), ("F", "M9 13.200a1.200 1.200 0 1 0 0 2.400 1.200 1.200 0 0 0 0-2.400zM15 13.200a1.200 1.200 0 1 0 0 2.400 1.200 1.200 0 0 0 0-2.400z")],
    "armoured_cab": [("L", "M3 17V6h9l4 4.500h5V17M10 9h1.500l1.800 2H10zM3 13.500h8"), ("F", "M6.500 15.500a2.200 2.200 0 1 0 0 4.400 2.200 2.200 0 0 0 0-4.400zM17 15.500a2.200 2.200 0 1 0 0 4.400 2.200 2.200 0 0 0 0-4.400z")],
    "retreat": [("L", "M9 4.500 4 9.500l5 5M4 9.500h10.200a5.400 5.400 0 0 1 0 10.800H9")],
    "sell": [("L", "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM15.500 8.600A4.600 4.600 0 1 0 15.500 15.400M6.800 10.800h6.400M6.800 13.200h6.400")],
    "cancel": [("L", "M5.500 5.500l13 13M18.500 5.500l-13 13")],
    "lock": [("F", "M5 10.500h14V21H5z"), ("L", "M8 10.500V7.500a4 4 0 0 1 8 0v3")],
    "work": [("F", "M20.800 6.600a5.400 5.400 0 0 1-7.200 6.600l-6.900 6.900a2.200 2.200 0 0 1-3.100-3.100l6.900-6.900a5.400 5.400 0 0 1 6.600-7.200l-3.200 3.200.600 2.700 2.700.600z")],
    # Äskulapstab. Das Rote Kreuz ist geschützt und hat in Spielen nichts zu suchen.
    "care": [("L", "M12 2.600V21.600M8.300 6.200c0-2.400 6.900-2.500 7.600.200.700 2.900-7.900 3.300-7.900 6.200 0 2.600 6.700 2.600 6.700 5 0 1.700-2.300 2.300-3.900 2.300"), ("F", "M8.300 4.600a1.700 1.700 0 1 0 0 3.400 1.700 1.700 0 0 0 0-3.400z")],
    "settings": [("L", "M12 8.500a3.500 3.500 0 1 0 0 7 3.500 3.500 0 0 0 0-7zM12 2.500v3M12 18.500v3M2.500 12h3M18.500 12h3M5.300 5.300l2.100 2.100M16.600 16.600l2.100 2.100M18.700 5.300l-2.100 2.100M7.400 16.600l-2.100 2.100")],
    "alert": [("L", "M12 3.500 22 20.500H2z"), ("F", "M11 9.500h2v6h-2zM11 16.800h2v2h-2z")],
    "done": [("L", "M4 12.500l5.500 5.500L20 6.500")],
    "lost": [("L", "M12 3a8 8 0 0 0-5 14.200V20.500h10V17.200A8 8 0 0 0 12 3zM10 20.500v-2.500M14 20.500v-2.500"), ("F", "M8.700 9.600a1.800 1.800 0 1 0 0 3.600 1.800 1.800 0 0 0 0-3.600zM15.300 9.600a1.800 1.800 0 1 0 0 3.600 1.800 1.800 0 0 0 0-3.600z")],
    "rally": [("L", "M6 21.500V3"), ("F", "M6 3.500 19 7.700 6 12z")],
    # Wer an Bord ist: Gewehr, Startrohr, Drohne mit Kamera, Drohne mit Sprengkopf
    "squad_infantry": [("F", "M1.500 15.800l1.700-5.300 9.300-1V8h2v1.300l8-.300v1.900l-8.200.700-.700 1.300 1.500 4.600-2.700.900-1.700-4.900H8.500l-1.200 2.700-2-.500.600-2.400-2.200.200-.800 2.300z")],
    "squad_anti_tank_team": [("F", "M2 16.300 15.300 7l2.500 3.500L4.500 19.800zM16.600 6.100 22.300 3.800 19.200 9.600zM9.300 17.300l2.500-1.700 2.300 3.300-2.500 1.700z")],
    "squad_drone_team": [("L", "M6 7l4 3.500M18 7l-4 3.500M6 17l4-3.500M18 17l-4-3.500M2.800 7h6.400M14.800 7h6.400M2.800 17h6.400M14.800 17h6.400"), ("F", "M8.800 9.600h6.400v4.800H8.800z")],
    "squad_attack_drone_team": [("L", "M6 5l4 3.500M18 5l-4 3.500M2.800 5h6.400M14.800 5h6.400"), ("F", "M8.300 7.600h7.400v4H8.300zM9.300 13h5.400v4L12 21.500 9.300 17z")],
    "star": [("F", "M12 2.500l2.900 6.300 6.900.800-5.100 4.700 1.400 6.800L12 17.700l-6.100 3.400 1.400-6.800L2.200 9.600l6.900-.800z")],
}


# Mauszeiger auf einem Raster von 48 mal 48, das sind auch ihre Bildpunkte. L zeichnet Linien, F füllt.
# Zeiger mit Pfeil klicken mit dessen Spitze links oben, die anderen mit der Mitte.
RED, GREEN, BLUE, GOLD, GREY = "#ff4a38", "#8ef07e", "#7fd0ff", "#ffd25e", "#c9cfc4"
ARROW = ("F", "M4 3v19l4.900-4.300 3.300 7.300 3.700-1.700-3.300-7.200 6.500-.500z", "#f4f7ee")
CURSOR_SHAPES = {
    "attack": [
        ("L", "M24 10a14 14 0 1 0 0 28 14 14 0 0 0 0-28zM24 3.500v12M24 32.500v12M3.500 24h12M32.500 24h12", RED),
        ("F", "M24 21.500a2.500 2.500 0 1 0 0 5 2.500 2.500 0 0 0 0-5z", RED),
    ],
    "move": [
        ("F", "M24 20l-6.500-9h4V3.500h5V11h4zM24 28l6.500 9h-4v7.500h-5V37h-4zM20 24l-9 6.500v-4H3.500v-5H11v-4zM28 24l9-6.500v4h7.500v5H37v4z", GREEN),
    ],
    "march": [("L", "M10 25 24 11 38 25M10 39 24 25 38 39", RED)],
    "enter": [
        ARROW, ("L", "M31 18h11v25H31", BLUE), ("F", "M17 28h10v-5.500l10 8.500-10 8.500V34H17z", BLUE),
    ],
    "repair": [
        ARROW,
        ("F", "M44.500 21.500a8.700 8.700 0 0 1-11.600 10.600l-9.700 9.700a3.500 3.500 0 0 1-5-5l9.700-9.700a8.700 8.700 0 0 1 10.600-11.600l-5.100 5.100 1 4.900 4.900 1z", GOLD),
    ],
    "supply": [ARROW, ("F", "M19 25.500 31.500 19 44 25.500v13L31.500 45 19 38.500z", GOLD), ("D", "M19 25.500l12.500 6.500L44 25.500M31.500 32v13", "#5a4310")],
    "escort": [ARROW, ("F", "M31 18l12 4.300v8.200c0 7.200-5 12-12 14.800-7-2.800-12-7.600-12-14.800v-8.200z", BLUE), ("F", "M31 26a4.300 4.300 0 1 0 0 8.600 4.300 4.300 0 0 0 0-8.600z", "#123347")],
    "capture": [ARROW, ("L", "M23 45V19", GREEN), ("F", "M23 19.500 44 25l-21 8.500z", GREEN)],
    "patrol": [
        ("L", "M9 20.500A15.500 15.500 0 0 1 36.500 15M39 27.500A15.500 15.500 0 0 1 11.500 33", GOLD),
        ("F", "M41.500 7.500v12.500H29zM6.500 40.500V28H19z", GOLD), ("F", "M24 21.500a2.500 2.500 0 1 0 0 5 2.500 2.500 0 0 0 0-5z", GOLD),
    ],
    "rally": [("L", "M24 24V5", GREEN), ("F", "M24 5l17 5.500L24 16.500z", GREEN), ("L", "M12.500 24a11.500 5.500 0 1 0 23 0 11.500 5.500 0 0 0-23 0z", GREEN)],
    "select": [("L", "M5 15V5h10M33 5h10v10M43 33v10H33M15 43H5V33", GREEN), ("F", "M24 21.500a2.500 2.500 0 1 0 0 5 2.500 2.500 0 0 0 0-5z", GREEN)],
    "deny": [("L", "M24 8a16 16 0 1 0 0 32 16 16 0 0 0 0-32zM12.700 12.700l22.600 22.600", GREY)],
}


def star(x, y, radius, color, turn=0.0):
    points = []
    for i in range(10):
        reach = radius if i % 2 == 0 else radius * 0.382
        angle = turn + i * math.pi / 5
        points.append(f"{x + reach * math.sin(angle):.2f},{y - reach * math.cos(angle):.2f}")
    return f'<polygon points="{" ".join(points)}" fill="{color}"/>'


def rect(x, y, width, height, color):
    return f'<rect x="{x}" y="{y}" width="{width}" height="{height}" fill="{color}"/>'


def flags():
    stripe = 60 / 13
    usa = [rect(0, 0, 90, 60, "#fff")]
    usa += [rect(0, round(i * stripe, 3), 90, round(stripe, 3), "#b22234") for i in range(0, 13, 2)]
    usa += [rect(0, 0, 40, round(stripe * 7, 3), "#3c3b6e")]
    usa += [star(5 + 7.5 * i, 5 + 7.5 * j, 2.4, "#fff") for i in range(5) for j in range(4)]
    ring = [(45 + 19 * math.sin(i * math.pi / 6), 30 - 19 * math.cos(i * math.pi / 6)) for i in range(12)]
    europe = [rect(0, 0, 90, 60, "#039")] + [star(x, y, 4.4, "#fc0") for x, y in ring]
    china = [rect(0, 0, 90, 60, "#de2910"), star(16, 16, 10, "#ffde00")]
    for x, y in [(31, 6), (37, 13), (37, 21), (31, 28)]:
        china.append(star(x, y, 3.4, "#ffde00", math.atan2(16 - x, y - 16)))
    russia = [rect(0, i * 20, 90, 20, color) for i, color in enumerate(["#fff", "#0039a6", "#d52b1e"])]
    ukraine = [rect(0, 0, 90, 30, "#0057b7"), rect(0, 30, 90, 30, "#ffd700")]
    return {"usa": usa, "europe": europe, "china": china, "russia": russia, "ukraine": ukraine}


def write(name, view, size, parts, folder=OUT):
    head = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {view}" width="{size[0]}" height="{size[1]}">'
    (folder / f"{name}.svg").write_text(head + "".join(parts) + "</svg>\n")


def cursor(shapes):
    """Erst alle Formen dick in Schwarz, dann farbig darüber."""
    ends = 'stroke-linecap="round" stroke-linejoin="round"'
    parts = []
    for kind, path, _ in shapes:
        if kind != "D":
            fill = "#0b0d09" if kind == "F" else "none"
            parts.append(f'<path d="{path}" fill="{fill}" stroke="#0b0d09" stroke-width="{4 if kind == "F" else 7}" {ends}/>')
    for kind, path, color in shapes:
        parts.append(
            f'<path d="{path}" fill="{color}"/>' if kind == "F"
            else f'<path d="{path}" fill="none" stroke="{color}" stroke-width="{3.2 if kind == "L" else 2}" {ends}/>'
        )
    return parts


OUT.mkdir(parents=True, exist_ok=True)
for name, shapes in SYMBOLS.items():
    parts = [
        f'<path d="{path}" fill="#fff"/>' if kind == "F"
        else f'<path d="{path}" fill="none" stroke="#fff" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/>'
        for kind, path in shapes
    ]
    write(name, "24 24", (96, 96), parts)
for name, parts in flags().items():
    write(f"flag_{name}", "90 60", (270, 180), parts)
CURSORS.mkdir(parents=True, exist_ok=True)
for name, shapes in CURSOR_SHAPES.items():
    write(name, "48 48", (48, 48), cursor(shapes), CURSORS)
