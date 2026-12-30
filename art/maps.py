#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Zeichnet die Karten für drei bis acht Spieler und die der neuen Landschaften.

    python3 art/maps.py [NAME …]        schreibt nach game/data/maps
    python3 art/maps.py --bild ORDNER   legt dazu Bilder ab (braucht Pillow)

Jede Karte beschreibt nur den Teil eines Spielers. `Board` dreht oder spiegelt ihn für alle anderen, so
hat es jeder gleich weit. Danach prüft `rts-headless survey`, ob alles Platz hat und erreichbar ist.
Koordinaten sind Zellen von vier Metern, x nach Osten, y nach Süden.
"""

import math
import sys
from pathlib import Path

MAPS = Path(__file__).parent.parent / "game/data/maps"
# Breite und Höhe von allem, was mit einem einzigen Zeichen auf der Karte steht
SIZES = {"$": (5, 3), "%": (3, 5), "o": (5, 5), "K": (9, 5), "F": (5, 5), "E": (9, 7), "B": (11, 4)}
START = 9


def noise(x, y, seed):
    """Weiches Rauschen zwischen -1 und 1."""

    def corner(i, j):
        n = (i * 374761393 + j * 668265263 + seed * 2147483647) & 0xFFFFFFFF
        n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
        return ((n ^ (n >> 16)) & 0xFFFF) / 32767.5 - 1.0

    i, j = math.floor(x), math.floor(y)
    u, v = x - i, y - j
    u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
    top = corner(i, j) * (1 - u) + corner(i + 1, j) * u
    low = corner(i, j + 1) * (1 - u) + corner(i + 1, j + 1) * u
    return top * (1 - v) + low * v


def rough(x, y, seed, scale):
    return noise(x / scale, y / scale, seed) * 0.7 + noise(x / scale * 2.3, y / scale * 2.3, seed + 7) * 0.3


class Board:
    """`turns` ist die Zahl der Drehungen um die Mitte, `flips` nennt zusätzliche Spiegelungen: "x" links und
    rechts, "y" oben und unten."""

    def __init__(self, name, title, landscape, text, size, turns=1, flips=""):
        self.name, self.title, self.landscape, self.text = name, title, landscape, text
        self.w, self.h = size
        self.cells = [["."] * self.w for _ in range(self.h)]
        self.cx, self.cy = (self.w - 1) / 2, (self.h - 1) / 2
        self.fixed = {}
        self.places = []
        self.seed = 0
        mirrors = [(1, 1)]
        if "x" in flips:
            mirrors += [(-a, b) for a, b in mirrors]
        if "y" in flips:
            mirrors += [(a, -b) for a, b in mirrors]
        self.ops = []
        for i in range(turns):
            c, s = math.cos(i * math.tau / turns), math.sin(i * math.tau / turns)
            if turns in (1, 2, 4):
                c, s = round(c), round(s)
            for a, b in mirrors:
                self.ops.append((c * a, -s * b, s * a, c * b))

    # Abbildungen

    def to(self, op, x, y):
        a, b, c, d = op
        x, y = x - self.cx, y - self.cy
        return self.cx + a * x + b * y, self.cy + c * x + d * y

    def back(self, op, x, y):
        a, b, c, d = op
        x, y = x - self.cx, y - self.cy
        return self.cx + a * x + c * y, self.cy + b * x + d * y

    def around(self, reach, turn=0.0):
        """Punkt so weit von der Mitte und so viele Grad neben Ostnordost, der Mitte des ersten von acht Plätzen"""
        angle = math.radians(turn - 22.5)
        return self.cx + reach * math.cos(angle), self.cy + reach * math.sin(angle)

    def inside(self, x, y):
        return 0 <= x < self.w and 0 <= y < self.h

    # Gelände

    def paint(self, symbol, shape, centre, reach, over=".", ops=None):
        """Setzt `symbol`, wo `shape(x, y)` wahr ist, und zwar für jeden Spieler. Weiter als `reach` vom
        Mittelpunkt entfernt wird nicht gesucht."""
        for op in ops or self.ops:
            mx, my = self.to(op, *centre)
            for y in range(max(0, math.floor(my - reach)), min(self.h, math.ceil(my + reach) + 1)):
                for x in range(max(0, math.floor(mx - reach)), min(self.w, math.ceil(mx + reach) + 1)):
                    if self.cells[y][x] in over and shape(*self.back(op, x, y)):
                        self.cells[y][x] = symbol

    def blob(self, symbol, x, y, rx, ry=None, angle=0.0, wild=0.35, over=".", scale=None):
        ry = ry or rx
        self.seed += 1
        seed, scale = self.seed, scale or max(min(rx, ry) * 0.8, 3.0)
        c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))

        def shape(px, py):
            dx, dy = px - x, py - y
            u, v = (dx * c + dy * s) / rx, (-dx * s + dy * c) / ry
            return u * u + v * v < (1 + rough(px, py, seed, scale) * wild) ** 2

        self.paint(symbol, shape, (x, y), max(rx, ry) * (1 + wild), over)

    def ridge(self, symbol, points, width, wild=0.35, over=".", sway=0.0, scale=5.0):
        """Fluss oder Bergkette entlang einer Linie. `sway` verbiegt sie um so viele Zellen."""
        self.seed += 1
        seed = self.seed
        xs, ys = [p[0] for p in points], [p[1] for p in points]
        centre = ((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2)
        reach = math.hypot(max(xs) - min(xs), max(ys) - min(ys)) / 2 + width + sway + 2

        def shape(px, py):
            bx = px + noise(px / 13, py / 13, seed + 31) * sway
            by = py + noise(px / 13, py / 13, seed + 57) * sway
            return distance(points, bx, by) < width / 2 * (1 + rough(px, py, seed, scale) * wild)

        self.paint(symbol, shape, centre, reach, over)

    def shore(self, symbol, side, depth, wild=3.0, over=".", scale=9.0):
        """Alles bis `depth` Zellen vom Rand `side` (N, S, W oder E)."""
        self.seed += 1
        seed = self.seed

        def shape(x, y):
            off = {"N": y, "S": self.h - 1 - y, "W": x, "E": self.w - 1 - x}[side]
            return off < depth + rough(x, y, seed, scale) * wild

        self.paint(symbol, shape, (self.cx, self.cy), max(self.w, self.h), over)

    def road(self, *points, width=2, over=".~#f^:"):
        """Gerade Stücke durch alle Punkte. Über Wasser entsteht eine Brücke, breit genug für Panzer."""
        self.lay(points, width, over)
        self.lay(points, max(width, 4), "~")

    def lay(self, points, width, over):
        for op in self.ops:
            line = [self.to(op, *p) for p in points]
            for (ax, ay), (bx, by) in zip(line, line[1:]):
                steps = max(int(math.hypot(bx - ax, by - ay) * 3), 1)
                for i in range(steps + 1):
                    x, y = ax + (bx - ax) * i / steps, ay + (by - ay) * i / steps
                    low = -(width - 1) / 2
                    for j in range(width * width):
                        # Halbe Schritte runden immer zur Mitte hin, sonst lägen Gespiegelte versetzt.
                        px = self.near(x + low + j % width, self.cx)
                        py = self.near(y + low + j // width, self.cy)
                        if self.inside(px, py) and self.cells[py][px] in over:
                            self.cells[py][px] = "="

    @staticmethod
    def near(value, middle):
        return math.ceil(value - 0.5 - 1e-6) if value > middle else math.floor(value + 0.5 + 1e-6)

    # Bauten

    def rect(self, symbol, x, y, w, h, over=".f^:"):
        """Rechteck mit der Ecke x, y. Bei einer Drehung um einen beliebigen Winkel bleibt es gerade."""
        for op in self.ops:
            mx, my = self.to(op, x + (w - 1) / 2, y + (h - 1) / 2)
            turned = abs(op[0]) < 0.5 and abs(op[1]) > 0.99
            ww, hh = (h, w) if turned else (w, h)
            left, top = self.near(mx - (ww - 1) / 2, self.cx), self.near(my - (hh - 1) / 2, self.cy)
            if mx > self.cx:
                left = self.near(mx + (ww - 1) / 2, self.cx) - ww + 1
            if my > self.cy:
                top = self.near(my + (hh - 1) / 2, self.cy) - hh + 1
            for j in range(hh):
                for i in range(ww):
                    if self.inside(left + i, top + j) and self.cells[top + j][left + i] in over:
                        self.cells[top + j][left + i] = symbol

    def houses(self, x, y, plan):
        """Häuserblock aus einer Zeile Text je Reihe Grundstücke, etwa ["hhH", "h.H"]."""
        for j, row in enumerate(plan):
            for i, symbol in enumerate(row):
                if symbol != ".":
                    self.rect(symbol, x + i * 3, y + j * 3, 3, 3)

    def clear(self, x, y, rx, ry, of="~#f"):
        for j in range(math.floor(y - ry), math.ceil(y + ry) + 1):
            for i in range(math.floor(x - rx), math.ceil(x + rx) + 1):
                if self.inside(i, j) and self.cells[j][i] in of:
                    self.cells[j][i] = "."

    def put(self, symbol, x, y, once=False):
        """Lager, Ölfeld oder ziviles Gebäude. Ringsum weichen Wasser und Fels, darunter auch der Wald. Mit
        `once` steht es nur einmal da."""
        for op in self.ops[:1] if once else self.ops:
            w, h = SIZES[symbol]
            # Lager drehen sich mit, damit es von jedem Startplatz gleich weit ist.
            mark = symbol
            if symbol == "$" and abs(op[2]) > abs(op[0]) + 0.01:
                w, h, mark = h, w, "%"
            px, py = self.to(op, x, y)
            px, py = self.near(px, self.cx), self.near(py, self.cy)
            if self.fixed.get((px, py)) == mark:
                continue
            self.clear(px, py, w / 2 + 3, h / 2 + 3, "~#")
            self.clear(px, py, w / 2 + 1, h / 2 + 1, "f")
            for j in range(-(h // 2), h // 2 + 1):
                for i in range(-(w // 2), w // 2 + 1):
                    found = self.cells[py + j][px + i]
                    if found not in ".^:f":
                        raise ValueError(f"{self.name}: {symbol} bei {px}, {py} steht auf „{found}“")
            self.fixed[px, py] = mark

    def start(self, x, y):
        """Ein Startplatz je Drehung und Spiegelung, mit ebenem Bauland ringsum."""
        for op in self.ops:
            px, py = self.to(op, x, y)
            px, py = self.near(px, self.cx), self.near(py, self.cy)
            if (px, py) not in self.places:
                self.places.append((px, py))

    def level(self, radius=START):
        """Räumt die Startplätze frei. Danach darf dort nichts mehr gezeichnet werden."""
        for px, py in self.places:
            for j in range(-radius, radius + 1):
                for i in range(-radius, radius + 1):
                    if i * i + j * j <= radius * radius + 2 and self.inside(px + i, py + j):
                        if self.cells[py + j][px + i] in "~#f^:":
                            self.cells[py + j][px + i] = "."

    def third(self, action, top, right):
        """Führt etwas für drei Plätze aus, oben und unten rechts, links unten gespiegelt. Eine Drehung um 120 Grad
        geht im Raster nicht auf, und schon ein quer statt längs liegendes Lager verlängert jede Fahrt."""
        kept = self.ops
        self.ops = [(1, 0, 0, 1)]
        action(*top)
        self.ops = [(1, 0, 0, 1), (-1, 0, 0, 1)]
        action(*right)
        self.ops = kept

    def fold(self):
        """Spiegelt das Gelände der rechten Hälfte nach links. Danach kommen nur noch Lager, Öl und Bauten hinzu."""
        for row in self.cells:
            for x in range(self.w // 2):
                row[x] = row[self.w - 1 - x]

    # Ausgabe

    def rows(self):
        cells = [row[:] for row in self.cells]
        for (x, y), symbol in self.fixed.items():
            cells[y][x] = symbol
        # Reihum gezählt, beginnend links oben: So liegen Nachbarn nebeneinander.
        around = sorted(self.places, key=lambda p: math.atan2(p[1] - self.cy, p[0] - self.cx) % math.tau)
        first = min(range(len(around)), key=lambda i: around[i][0] * 1.0 + around[i][1] * 1.01)
        for number in range(len(around)):
            x, y = around[(first + number) % len(around)]
            cells[y][x] = str(number + 1)
        return ["".join(row) for row in cells]

    def write(self):
        head = [f"!name {self.title}", f"!landscape {self.landscape}", f"!text {self.text}"]
        (MAPS / f"{self.name}.txt").write_text("\n".join(head + self.rows()) + "\n", encoding="utf-8")


def distance(points, x, y):
    best = 1e9
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        dx, dy = bx - ax, by - ay
        length = dx * dx + dy * dy
        share = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / length)) if length else 0.0
        best = min(best, math.hypot(x - ax - share * dx, y - ay - share * dy))
    return best


# Zwei Spieler


def fischerdorf():
    b = Board(
        "fischerdorf", "Fischerdorf", "coast",
        "Hinter dem Hafen liegt das Dorf, dahinter die Dünen. Wer den Kai hält, sieht die ganze Bucht.",
        (113, 82), flips="x",
    )
    b.shore("~", "N", 12, wild=4)
    b.blob("~", 56, 12, 20, 9, wild=0.2)
    b.blob("#", 25, 15, 5, 4)
    b.rect("P", 46, 21, 21, 7, over=".~")
    b.shore(":", "N", 16, wild=5)
    # Dünen und Wald im Süden
    b.blob("^", 56, 73, 9, 5)
    b.blob("^", 24, 38, 6, 4, -15)
    b.blob(":", 34, 72, 9, 4)
    b.blob("f", 40, 76, 12, 5)
    b.blob("f", 5, 40, 6, 9)
    b.blob("f", 33, 50, 6, 5)
    b.blob("f", 29, 26, 5, 3)
    b.blob("#", 45, 55, 3, 2.4)
    b.start(15, 61)
    b.level()
    # Küstenstraße, Dorfstraße und der Weg nach Süden
    b.road((0, 30), (112, 30), width=2)
    b.road((56, 30), (56, 44), width=3)
    b.road((40, 30), (40, 44), (56, 44))
    b.road((49, 44), (49, 81))
    b.road((22, 81), (22, 47), (12, 47), (12, 30))
    b.houses(43, 32, ["hhHh", "hhhh"])
    b.houses(43, 39, ["Hhhh"])
    b.houses(52, 47, ["hhh"])
    b.houses(39, 47, ["hhh"])
    b.houses(25, 32, ["hh.h"])
    b.put("$", 28, 58)
    b.put("$", 28, 74)
    b.put("$", 30, 42)
    b.put("$", 42, 70)
    b.put("o", 8, 74)
    b.put("o", 18, 24)
    b.put("K", 56, 61)
    return b


def alpenpass():
    b = Board(
        "alpenpass", "Alpenpass", "alpine",
        "Zwei Täler, dazwischen der Berg. Oben am Pass wartet ein Hotel mit bester Aussicht auf den Gegner.",
        (126, 84), turns=2,
    )
    # Bergkette von Nord nach Süd mit dem Pass in der Mitte
    b.ridge("#", [(58, 0), (52, 14), (56, 27)], 15, wild=0.4, sway=3)
    b.blob("^", 54, 33, 13, 8, wild=0.3)
    b.blob("#", 47, 40, 4, 3)
    b.blob("^", 41, 20, 8, 6)
    b.blob("^", 30, 74, 14, 6)
    b.blob("#", 5, 3, 11, 6)
    b.blob("#", 27, 81, 12, 4)
    b.blob("#", 29, 43, 5, 4, 30)
    b.blob("~", 11, 67, 9, 6, 20)
    b.ridge("~", [(11, 67), (14, 75), (10, 84)], 4, sway=2)
    b.blob("f", 40, 10, 8, 7)
    b.blob("f", 24, 32, 7, 4)
    b.blob("f", 38, 52, 9, 6, 20)
    b.blob("f", 5, 46, 6, 9)
    b.blob("f", 40, 70, 7, 5)
    b.blob("f", 22, 5, 9, 4)
    b.blob(":", 43, 31, 4, 7, 20)
    b.start(19, 20)
    b.level()
    # Straße über den Pass und die beiden Talstraßen
    b.road((34, 0), (34, 26), (46, 36), (62, 41))
    b.road((0, 38), (18, 38), (34, 26))
    b.road((18, 38), (18, 54), (34, 60), (60, 60))
    b.houses(8, 41, ["hh", "h."])
    b.houses(37, 55, ["h.hh"])
    b.houses(53, 34, ["H"])
    b.put("$", 31, 13)
    b.put("$", 9, 31)
    b.put("$", 28, 50)
    b.put("$", 47, 66)
    b.put("o", 6, 19)
    b.put("o", 47, 48)
    b.put("F", 33, 34)
    return b


def raffinerie():
    b = Board(
        "raffinerie", "Raffinerie", "industrial",
        "In der Mitte brennt die Fackel, ringsum liegt das Öl. Wer die Anlage hält, muss sich um Geld nicht sorgen.",
        (127, 87), turns=2,
    )
    # Halden, Klärteiche und Birken auf der Brache
    b.blob("^", 58, 10, 11, 5, 10)
    b.blob("#", 71, 7, 5, 3)
    b.blob("~", 9, 58, 8, 6)
    b.blob(":", 20, 60, 6, 4)
    b.blob("^", 27, 73, 12, 5)
    b.blob("#", 14, 79, 6, 3)
    b.blob("f", 5, 4, 9, 5)
    b.blob("f", 33, 31, 5, 4)
    b.blob("f", 43, 61, 5, 6)
    b.blob("f", 4, 40, 4, 7)
    b.blob("f", 60, 25, 6, 3)
    b.start(20, 21)
    b.level()
    # Werksstraße um die Anlage, Zufahrten von zwei Seiten
    b.road((49, 56), (49, 30), (77, 30), width=3)
    b.road((49, 38), (42, 38), (42, 0))
    b.road((42, 38), (0, 47))
    b.houses(52, 33, ["Hhh"])
    b.houses(52, 36, ["h"])
    b.houses(66, 33, ["hh"])
    b.rect("P", 30, 47, 15, 7)
    b.houses(31, 55, ["hh"])
    b.rect("g", 84, 0, 2, 24)
    b.put("$", 33, 15)
    b.put("$", 27, 34)
    b.put("$", 53, 68)
    b.put("o", 7, 15)
    b.put("o", 12, 34)
    b.put("o", 56, 18)
    b.put("E", 63, 43)
    return b


# Drei Spieler


def dreilaendereck():
    b = Board(
        "dreilaendereck", "Dreiländereck", "temperate",
        "Drei Flüsse treffen sich, drei Heere auch. Wer zuerst angreift, hat den Dritten im Rücken.",
        (157, 134), turns=3,
    )
    # Der Mittelpunkt liegt tiefer, weil oben nur einer startet.
    b.cy = 77
    b.blob("~", 78, 77, 10, 10, wild=0.12)
    b.ridge("~", [(78, 77), (78, 108), (80, 134), (76, 180)], 6, sway=3, wild=0.25)
    b.blob("^", 62, 111, 8, 6, 20)
    b.blob("^", 99, 110, 7, 6)
    b.blob("#", 91, 126, 5, 4)
    b.blob("f", 66, 97, 7, 6)
    b.blob("f", 90, 98, 6, 8)
    b.blob("f", 63, 126, 9, 6)
    b.blob("f", 105, 124, 9, 6)
    b.blob("^", 78, 46, 9, 5)
    b.blob("#", 70, 42, 3, 2.5)
    b.blob("f", 87, 39, 6, 4)
    b.blob("^", 101, 14, 7, 5, 30)
    b.blob("f", 61, 12, 5, 7, 20)
    b.blob("f", 108, 36, 5, 7, -40)
    # Unten liegen sich zwei gegenüber. Rücken sie nicht auseinander, hat der Dritte Ruhe vor beiden.
    b.third(b.start, (78, 20), (130, 104))
    b.level()
    # Ring um den See, von jedem Startplatz eine Straße dorthin, zwei Brücken je Fluss
    b.road((78, 56), (60, 66.6), (60, 87.4), (78, 98))
    b.road((78, 29), (78, 56), width=3)
    b.road((55, 0), (55, 40))
    b.road((48, 95), (62, 118), (96, 118), (109, 95))
    for cell in [(0, 0), (156, 0)]:
        x, y = cell
        b.ops, kept = b.ops[:1], b.ops
        b.blob("#", x, y, 14, 9)
        b.blob("f", x, y + 12, 16, 12)
        b.blob("^", x, y + 28, 14, 7)
        b.ops = kept
    b.houses(66, 60, ["hh"])
    b.houses(84, 58, ["hh"])
    # Gedreht gleicht links nicht genau rechts, und das entschied hier Partien.
    b.fold()
    b.third(b.put, ("$", 69, 33), ("%", 114, 106))
    b.third(b.put, ("$", 94, 32), ("%", 128, 86))
    b.third(b.put, ("$", 97, 49), ("%", 113, 77))
    b.third(b.put, ("o", 91, 15), ("o", 125, 119))
    b.third(b.put, ("o", 62, 50), ("o", 93, 104))
    b.put("F", 78, 63)
    return b


def dreibrunnen():
    b = Board(
        "dreibrunnen", "Drei Brunnen", "desert",
        "Drei Brunnen, drei Lager und ein Hügel, von dem man alle sieht. Schatten gibt es nur am Wasser.",
        (157, 134), turns=3,
    )
    # Der Mittelpunkt liegt tiefer, weil oben nur einer startet.
    b.cy = 77
    b.blob("^", 78, 77, 16, 15, wild=0.2)
    b.blob("#", 78, 94, 8, 3.5)
    # Brunnen zwischen je zwei Lagern, dahinter Felsen
    b.blob("~", 78, 109, 6, 4, wild=0.2)
    b.blob("f", 68, 108, 4, 5, 20)
    b.blob("f", 88, 108, 4, 5, -20)
    b.ridge("#", [(72, 122), (76, 134), (74, 150)], 8, sway=2)
    b.blob(":", 57, 104, 8, 5, 40)
    b.blob(":", 98, 107, 8, 5, -40)
    b.blob("^", 60, 40, 8, 5, -20)
    b.blob("#", 99, 42, 5, 3, 30)
    b.blob("#", 57, 14, 4, 6)
    b.blob(":", 102, 13, 9, 6, 20)
    b.start(78, 20)
    b.level()
    b.road((78, 29), (78, 53), width=3)
    b.road((78, 53), (57.2, 65), (57.2, 89), (78, 101))
    b.houses(66, 55, ["hh"])
    b.houses(86, 57, ["h"])
    b.ops, kept = b.ops[:1], b.ops
    for x in (0, 156):
        b.blob("#", x, 0, 16, 9)
        b.blob("^", x, 14, 17, 9)
        b.blob(":", x, 32, 14, 8)
    b.ops = kept
    # Gedreht gleicht links nicht genau rechts, und das entschied hier Partien.
    b.fold()
    b.third(b.put, ("$", 60, 28), ("$", 129, 85))
    b.third(b.put, ("$", 96, 28), ("$", 111, 118))
    b.third(b.put, ("$", 86, 47), ("$", 100, 99))
    b.third(b.put, ("$", 97, 59), ("$", 84, 102))
    b.third(b.put, ("o", 64, 13), ("o", 140, 97))
    b.third(b.put, ("o", 94, 14), ("o", 125, 122))
    b.put("F", 78, 77)
    return b


# Vier Spieler


def containerhafen():
    b = Board(
        "containerhafen", "Containerhafen", "coast",
        "Zwischen zwei Meeren verläuft der Hafenkanal. Drei Brücken führen hinüber, und alle wollen sie haben.",
        (161, 135), flips="xy",
    )
    b.shore("~", "N", 9, wild=3)
    b.ridge("~", [(80, 0), (80, 67)], 17, wild=0.0)
    b.shore(":", "N", 13, wild=5)
    b.blob("#", 31, 11, 5, 4)
    b.rect("P", 54, 14, 18, 14, over=".~:")
    b.rect("P", 54, 37, 18, 18, over=".~:")
    b.blob("^", 31, 56, 8, 5)
    b.blob("f", 8, 55, 8, 8)
    b.blob("f", 43, 48, 4, 6)
    b.blob("f", 36, 17, 5, 3)
    b.blob("f", 22, 45, 7, 4)
    b.start(20, 23)
    b.level()
    b.road((0, 67), (160, 67), width=3)
    b.road((50, 0), (50, 67))
    b.road((50, 32), (80, 32), width=3)
    b.road((50, 32), (33, 32), (33, 43), (14, 43), (14, 67))
    b.houses(37, 21, ["hhH", "hhh"])
    b.houses(37, 36, ["Hh"])
    b.houses(38, 60, ["Hhhh"])
    b.houses(54, 59, ["HHhH"])
    b.put("$", 32, 20)
    b.put("$", 25, 51)
    b.put("$", 44, 55)
    b.put("o", 7, 17)
    b.put("o", 7, 35)
    b.put("F", 43, 45)
    return b


def huettenwerk():
    b = Board(
        "huettenwerk", "Hüttenwerk", "industrial",
        "In der Mitte die Raffinerie, ringsum Hallen, Halden und Gleise. Öl gibt es reichlich, Deckung auch.",
        (145, 145), turns=4,
    )
    # Schlackehalden, Klärteiche und Birken auf der Brache
    b.blob("^", 63, 20, 12, 7, 10)
    b.blob(":", 63, 20, 7, 4, 10, over="^.")
    b.blob("#", 55, 30, 4, 3)
    b.blob("~", 14, 58, 8, 6, 30)
    b.blob(":", 17, 68, 7, 3)
    b.blob("^", 33, 45, 6, 5)
    b.blob("f", 5, 5, 8, 6)
    b.blob("f", 49, 7, 8, 5)
    b.blob("f", 5, 44, 6, 7)
    b.blob("f", 40, 57, 5, 5)
    b.start(21, 27)
    b.level()
    # Werksstraßen als Ring, Zufahrten von jedem Rand
    b.road((50, 50), (94, 50))
    b.road((42, 0), (42, 38), (58, 50))
    b.road((42, 38), (0, 38))
    b.houses(54, 53, ["hhh", "h.."])
    b.houses(65, 53, ["H"])
    b.houses(77, 53, ["Hhh"])
    b.houses(47, 41, ["h"])
    b.houses(77, 35, ["hhhh", "hhhh"])
    b.houses(77, 42, ["HHhh"])
    b.houses(60, 41, ["hhh"])
    b.rect("P", 91, 34, 13, 13)
    # Werksbahn bis vor die Tore
    b.rect("g", 0, 71, 42, 2)
    b.put("$", 34, 18)
    b.put("$", 17, 47)
    b.put("$", 60, 11)
    b.put("$", 58, 63)
    b.put("o", 8, 16)
    b.put("o", 36, 32)
    b.put("E", 72, 72)
    b.put("F", 86, 18)
    return b


def gartenstadt():
    b = Board(
        "gartenstadt", "Gartenstadt", "suburb",
        "Reihenhäuser, Hecken und ein See mit Liegewiese. Um die Ruhe am Sonntag ist es geschehen.",
        (149, 117), flips="xy",
    )
    b.blob("~", 74, 58, 12, 8, wild=0.1)
    b.blob("f", 55, 56, 5, 7)
    b.blob("f", 5, 58, 7, 9)
    b.blob("f", 70, 4, 8, 4)
    b.blob("#", 34, 57, 4, 2.5)
    b.blob("f", 40, 6, 7, 4)
    b.start(18, 21)
    b.level()
    # Wohnstraßen im Raster, in der Mitte der Park
    b.road((0, 38), (148, 38))
    b.road((44, 0), (44, 58))
    b.road((30, 38), (30, 58))
    b.road((44, 24), (74, 24))
    b.road((59, 24), (59, 38))
    b.road((44, 50), (56, 50), (60, 48), (74, 48))
    b.road((74, 0), (74, 24), width=3)
    b.houses(47, 26, ["hhhh", "h..h", "hhhh"])
    b.houses(61, 26, ["hhhh", "h..h", "hhhh"])
    b.houses(47, 17, ["hh.hh", "hhhhh"])
    b.houses(65, 17, ["hhh", "hhh"])
    b.houses(47, 40, ["hhhH", "hhhH"])
    b.houses(32, 41, ["h.hh", "h.hh"])
    b.houses(32, 49, ["hh.h"])
    b.houses(18, 41, ["hhhh", "h..h"])
    b.rect("P", 62, 7, 10, 8)
    b.put("$", 31, 13)
    b.put("$", 10, 33)
    b.put("$", 53, 10)
    b.put("o", 8, 46)
    b.put("o", 35, 29)
    b.put("K", 74, 43)
    return b


def oase():
    b = Board(
        "oase", "Oase", "desert",
        "Rundum Sand, in der Mitte Wasser und Palmen. Wer sie hält, kämpft im Schatten.",
        (145, 145), turns=4,
    )
    b.blob("~", 72, 72, 9, 9, wild=0.15)
    b.blob("f", 84, 62, 7, 4, 40)
    b.blob("f", 61, 60, 4, 6, 40)
    # Dünenfelder und Felsriegel zwischen den Lagern
    b.blob(":", 24, 26, 18, 11, 45)
    b.blob("#", 36, 38, 9, 4, -45)
    b.blob("^", 14, 14, 9, 7)
    b.blob("#", 9, 30, 5, 7)
    b.blob("^", 52, 38, 7, 5, 20)
    b.blob(":", 94, 34, 9, 6, 30)
    b.blob("#", 49, 24, 3.5, 5, 20)
    b.blob("#", 98, 20, 5, 4)
    b.blob("^", 101, 39, 6, 5)
    b.start(72, 20)
    b.level()
    b.road((72, 29), (72, 52), width=3)
    b.road((72, 52), (57, 57), (52, 72))
    b.road((0, 52), (24, 52), (38, 58), (52, 58))
    b.houses(76, 44, ["hhh", "h.h", "hhh"])
    b.houses(61, 45, ["hhH", "h.h"])
    b.put("$", 59, 14)
    b.put("$", 86, 28)
    b.put("$", 54, 52)
    b.put("o", 86, 10)
    b.put("o", 60, 32)
    b.put("F", 95, 46)
    return b


def polarstation():
    b = Board(
        "polarstation", "Polarstation", "arctic",
        "Eine Forschungsstation am Ende der Welt. Gefroren ist hier alles, nur die Lage ist brenzlig.",
        (145, 145), turns=4,
    )
    # Tümpel im Eis, Felsen und Schneefelder zwischen je zwei Lagern
    b.blob("~", 56, 20, 11, 7, 15)
    b.blob("^", 58, 41, 8, 6)
    b.blob("#", 89, 19, 9, 5, -20)
    b.blob("^", 92, 31, 8, 5)
    b.blob("f", 86, 44, 7, 4)
    b.blob("#", 45, 47, 6, 3, -45)
    b.blob(":", 76, 7, 8, 4)
    b.blob("f", 8, 8, 9, 6, -45)
    b.blob("^", 41, 6, 7, 4)
    b.blob("f", 47, 33, 4, 5)
    b.start(21, 27)
    b.level()
    # Der Zaun der Station ist eine Straße, zu jedem Lager führt eine Piste.
    b.road((57, 57), (87, 57), width=3)
    b.road((57, 57), (50, 57), (33, 36))
    b.road((72, 57), (72, 0))
    b.houses(61, 61, ["Hh", "h."])
    b.houses(78, 61, ["hH"])
    b.rect("P", 75, 46, 9, 8)
    b.houses(60, 51, ["hhh"])
    b.put("$", 35, 21)
    b.put("$", 20, 48)
    b.put("$", 80, 28)
    b.put("o", 9, 37)
    b.put("o", 30, 41)
    b.put("F", 72, 72)
    return b


def talsperre():
    b = Board(
        "talsperre", "Talsperre", "alpine",
        "Der Stausee teilt das Tal. Hinüber geht es über die Mauer oder auf dem langen Weg um das Ufer.",
        (165, 137), flips="xy",
    )
    b.blob("~", 82, 68, 33, 12, wild=0.15)
    # Bergrücken zwischen den Nachbarn und an den Enden des Sees
    b.ridge("#", [(64, -4), (66, 12), (70, 24)], 10, sway=2)
    b.blob("^", 71, 32, 8, 6)
    b.ridge("#", [(-4, 68), (18, 68)], 13, sway=2)
    b.blob("^", 24, 64, 8, 6)
    b.blob("#", 58, 50, 5, 3, 20)
    b.blob("f", 48, 8, 8, 5)
    b.blob("f", 6, 8, 8, 7)
    b.blob("f", 52, 34, 6, 5)
    b.blob("f", 38, 58, 6, 4)
    b.blob("f", 6, 54, 7, 5)
    b.start(24, 26)
    b.level()
    # Die Mauer in der Mitte, die Uferstraßen und die Straße ins Dorf
    b.road((82, 0), (82, 68), width=4)
    b.road((0, 43), (82, 43))
    b.road((44, 43), (44, 68), width=3)
    b.houses(47, 45, ["hhh"])
    b.houses(67, 45, ["hhhh"])
    b.houses(31, 45, ["hh"])
    b.put("$", 38, 19)
    b.put("$", 12, 39)
    b.put("$", 55, 23)
    b.put("$", 68, 53)
    b.put("o", 9, 21)
    b.put("o", 36, 35)
    b.put("F", 34, 68)
    return b


def autobahnkreuz():
    b = Board(
        "autobahnkreuz", "Autobahnkreuz", "suburb",
        "Zwei Autobahnen, ein Kreuz und kein Stau, nur Panzer. Wer hier steht, kommt überall schnell hin.",
        (149, 149), turns=4,
    )
    b.blob("f", 60, 9, 6, 6)
    b.blob("f", 6, 6, 8, 6)
    b.blob("f", 87, 48, 6, 4)
    b.blob("~", 90, 27, 8, 6)
    b.blob("f", 99, 30, 4, 6)
    b.blob("^", 61, 47, 6, 4, -45)
    b.blob("#", 50, 50, 3, 2.5)
    b.blob("^", 44, 8, 6, 4)
    b.start(24, 30)
    b.level()
    # Zwei Autobahnen, die Rampen dazwischen und die Landstraße in die Orte
    b.road((74, 0), (74, 74), width=5)
    b.road((74, 52), (52, 74), width=3)
    b.road((36, 36), (60, 60))
    b.road((44, 44), (44, 20), (74, 20))
    b.houses(47, 23, ["hhhh.hh", "h..h.hh"])
    b.houses(47, 31, ["hhhhhhh"])
    b.houses(50, 13, ["hhhh"])
    b.houses(80, 9, ["hh.h", "hh.h"])
    b.houses(56, 64, ["Hh"])
    b.rect("P", 80, 33, 12, 9)
    b.houses(94, 40, ["HH"])
    b.put("$", 38, 24)
    b.put("$", 20, 49)
    b.put("$", 62, 41)
    b.put("o", 11, 20)
    b.put("o", 34, 41)
    b.put("K", 100, 9)
    return b


def schaerengarten():
    b = Board(
        "schaerengarten", "Schärengarten", "coast",
        "Vier Inseln und in der Mitte eine fünfte mit dem Funkturm. Ohne Brücken kommt hier niemand weit.",
        (165, 165), turns=4,
    )
    b.shore("~", "N", 7, wild=3)
    b.ridge("~", [(82, 0), (82, 54)], 17, wild=0.35, sway=2)
    b.blob("~", 82, 82, 32, 32, wild=0.1)
    b.blob(".", 82, 82, 17, 17, wild=0.15, over="~")
    b.shore(":", "N", 11, wild=4)
    b.blob("#", 53, 14, 5, 3)
    b.blob("#", 14, 14, 6, 5)
    b.blob("^", 61, 33, 6, 5)
    b.blob("f", 60, 46, 5, 6)
    b.blob("f", 48, 52, 6, 4)
    b.blob("f", 15, 62, 5, 5)
    b.blob("^", 47, 17, 7, 4)
    b.blob("f", 66, 17, 4, 5)
    b.start(31, 33)
    b.level()
    # Zwei Brücken zu jedem Nachbarn, eine zur Mitte
    b.road((22, 45), (60, 25), (104, 25), width=3)
    b.road((40, 42), (72, 72), width=3)
    b.road((58, 60), (58, 42), (106, 42))
    b.houses(62, 28, ["hhh"])
    b.houses(100, 45, ["hh"])
    b.houses(44, 34, ["hhh", "h.h"])
    b.put("$", 44, 25)
    b.put("$", 26, 57)
    b.put("$", 58, 66)
    b.put("$", 82, 72)
    b.put("o", 17, 30)
    b.put("o", 34, 50)
    b.put("F", 82, 82)
    return b


# Sechs Spieler


def gipfelring():
    b = Board(
        "gipfelring", "Gipfelring", "alpine",
        "Sechs Täler, ein Berg. Über die Pässe kommt man zum Nachbarn, oben auf dem Plateau zu allen.",
        (185, 167), turns=6, flips="y",
    )
    # Der Gipfel mit sechs Aufgängen, dazwischen Felswände
    b.blob("^", 92, 83, 25, 25, wild=0.12)
    b.blob("#", 114, 70.3, 7, 4, 60)
    # Grate zwischen den Tälern
    b.ridge("#", [(146, 52), (158, 45), (178, 34)], 9, wild=0.4)
    b.blob("^", 146, 51, 9, 6, -30, over=".")
    b.blob("^", 146, 83, 6, 5)
    b.blob("f", 134, 76, 4, 3)
    b.blob("f", 147, 66, 6, 4, -30)
    b.blob("~", 176, 70, 5, 6)
    # In den Ecken der Karte schließt sich der Ring
    corners = b.ops
    b.ops = [(1, 0, 0, 1), (-1, 0, 0, 1), (1, 0, 0, -1), (-1, 0, 0, -1)]
    b.blob("#", 181, 5, 16, 11, 20)
    b.blob("f", 168, 22, 14, 9, 40, over=".")
    b.blob("^", 158, 8, 10, 6, over=".")
    # Wer im Westen und Osten beginnt, ist für niemanden der nächste Gegner und übersteht die ersten Gefechte
    # besser. Dafür fahren seine Transporter 45 statt 36 m. Rücken die Ecken so weit auseinander, dass er doch
    # der nächste ist, kippt die Karte schlagartig.
    b.start(170, 83)
    b.start(127, 143)
    b.ops = corners
    b.level()
    b.road((152, 83), (105, 83), width=3)
    b.road((105, 83), (98.5, 71.7))
    b.road((138, 83), (115, 43.2))
    b.houses(124, 86, ["hh"])
    # Drehungen um 60 Grad gehen nicht auf. Damit jeder gleich weit fährt, sind Lager und Öl gespiegelt.
    b.ops = [(1, 0, 0, 1), (-1, 0, 0, 1), (1, 0, 0, -1), (-1, 0, 0, -1)]
    for symbol, x, y in [("$", 161, 69), ("$", 140, 69), ("o", 178, 97), ("o", 151, 64)]:
        b.put(symbol, x, y)
    for symbol, x, y in [("$", 140, 137), ("$", 113, 139), ("$", 130, 119), ("$", 123, 158), ("o", 140, 154), ("o", 145, 122)]:
        b.put(symbol, x, y)
    b.put("K", 92, 83)
    return b


def seenplatte():
    b = Board(
        "seenplatte", "Seenplatte", "temperate",
        "Drei gegen drei, dazwischen hundert Wege ums Wasser. Wer die Dämme sperrt, bestimmt die Front.",
        (209, 193), flips="xy",
    )
    # Seen und Verbindungen in der Mitte
    b.blob("~", 104, 15, 12, 10)
    b.blob("~", 25, 49, 10, 8, 30)
    b.blob("~", 63, 74, 11, 8, 20)
    b.blob("~", 90, 51, 7, 8, -15)
    b.blob("~", 104, 96, 11, 8, wild=0.2)
    b.ridge("~", [(90, 51), (79, 67), (63, 74)], 4, sway=2)
    b.blob("~", 8, 66, 5, 7)
    b.blob("f", 90, 22, 4, 6)
    b.blob("f", 40, 38, 6, 5)
    b.blob("f", 72, 90, 8, 4)
    b.blob("f", 47, 68, 4, 6)
    b.blob("f", 14, 14, 12, 9)
    b.blob("f", 6, 45, 6, 8)
    b.blob("^", 22, 30, 9, 7)
    b.blob("^", 100, 76, 7, 6)
    b.blob("^", 36, 80, 6, 4)
    b.blob("#", 88, 78, 4, 3)
    b.blob("#", 104, 32, 5, 3)
    # Rücken die Ecken nicht zusammen, sind die Seiten für zwei Nachbarn zugleich der nächste Gegner.
    b.start(66, 26)
    b.start(20, 96)
    b.level()
    # Landstraßen quer durch, verbunden hinter der Front
    b.road((66, 0), (66, 14))
    b.road((66, 35), (66, 50), (52, 62), (46, 96), width=3)
    b.road((66, 50), (78, 62), (104, 62), width=3)
    b.road((29, 96), (104, 96), width=3)
    b.road((92, 62), (92, 96))
    b.houses(95, 65, ["hh.h"])
    b.houses(77, 98, ["hh", "h."])
    b.houses(56, 53, ["hh"])
    b.put("$", 79, 18)
    b.put("$", 52, 22)
    b.put("$", 78, 40)
    b.put("$", 28, 83)
    b.put("$", 38, 86)
    b.put("o", 54, 10)
    b.put("o", 85, 31)
    b.put("o", 9, 84)
    b.put("F", 104, 45)
    b.put("F", 40, 62)
    return b


def bernsteinkueste():
    b = Board(
        "bernsteinkueste", "Bernsteinküste", "coast",
        "Drei Heere am Nordstrand, drei am Südstrand, dazwischen Dünen und ein Dorf. Badewetter ist trotzdem.",
        (217, 185), flips="xy",
    )
    b.shore("~", "N", 13, wild=5)
    b.shore(":", "N", 20, wild=5)
    # Dünen und Kiefernwald in der Mitte
    b.blob("^", 72, 78, 13, 6, 15)
    b.blob("f", 48, 86, 12, 6)
    b.blob("^", 20, 92, 11, 7)
    b.blob("f", 90, 92, 7, 6)
    b.blob("#", 60, 92, 4, 4)
    b.blob("f", 69, 40, 6, 9)
    b.blob("^", 68, 26, 7, 4)
    b.blob("f", 5, 70, 6, 9)
    b.blob("~", 34, 92, 6, 4)
    b.start(30, 52)
    b.start(108, 33)
    b.level()
    # Küstenstraße, drei Wege durch die Dünen
    b.road((0, 63), (216, 63), width=3)
    b.road((74, 63), (74, 92), width=3)
    b.road((108, 63), (108, 82), (98, 82), (98, 92))
    b.road((8, 63), (8, 92))
    b.houses(77, 66, ["hhhh.hh", "hh"])
    b.houses(80, 54, ["hhh"])
    b.houses(55, 66, ["hhh"])
    b.houses(54, 56, ["hh"])
    b.put("$", 50, 45)
    b.put("$", 15, 57)
    b.put("$", 87, 32)
    b.put("$", 32, 72)
    b.put("$", 98, 71)
    b.put("$", 72, 53)
    b.put("o", 18, 38)
    b.put("o", 46, 56)
    b.put("o", 95, 48)
    b.put("F", 81, 82)
    b.put("K", 108, 92)
    return b


def salzwueste():
    b = Board(
        "salzwueste", "Salzwüste", "desert",
        "Wo früher ein See war, steht jetzt die Hitze. Über die Pfanne geht es am kürzesten, aber nie am schnellsten.",
        (185, 167), turns=6, flips="y",
    )
    b.blob(":", 92, 83, 27, 27, wild=0.15)
    b.blob("^", 92, 83, 9, 9, wild=0.2, over=":")
    # Felsriegel und Dünen zwischen den Lagern
    b.ridge("#", [(134, 59), (150, 49.5)], 7, wild=0.5)
    b.blob("^", 158, 45, 11, 6, -30)
    b.blob("^", 126, 74, 5, 4)
    b.blob("#", 121, 83, 3, 5)
    b.blob("f", 145, 74, 4, 3)
    b.blob("~", 141, 87, 4, 3)
    b.blob(":", 174, 68, 7, 5, 30)
    corners = b.ops
    b.ops = [(1, 0, 0, 1), (-1, 0, 0, 1), (1, 0, 0, -1), (-1, 0, 0, -1)]
    b.blob("#", 180, 6, 15, 9, 20)
    b.blob("^", 166, 20, 14, 9, 40)
    b.blob(":", 156, 7, 10, 6)
    # Wie beim Gipfelring liegen die beiden im Westen und Osten weiter außen, weil sie zwei nahe Nachbarn haben.
    b.start(170, 83)
    b.start(126, 143)
    b.ops = corners
    b.level()
    b.road((154, 83), (101, 83), width=3)
    b.road((130, 83), (111, 50.1))
    b.houses(133, 77, ["hh"])
    b.ops = [(1, 0, 0, 1), (-1, 0, 0, 1), (1, 0, 0, -1), (-1, 0, 0, -1)]
    for symbol, x, y in [("$", 170, 65), ("$", 148, 71), ("o", 178, 97), ("o", 151, 64)]:
        b.put(symbol, x, y)
    for symbol, x, y in [("$", 140, 137), ("$", 112, 139), ("$", 129, 119), ("$", 122, 158), ("o", 139, 154), ("o", 145, 122)]:
        b.put(symbol, x, y)
    b.put("F", 92, 83)
    return b


def packeis():
    b = Board(
        "packeis", "Packeis", "arctic",
        "Der Sund trennt zwei Küsten und friert nie ganz zu. Auf der Insel steht ein Funkturm, der alles hört.",
        (201, 185), flips="xy",
    )
    # Der Sund mit der Insel, dazu Buchten und Felsküste
    b.ridge("~", [(50, 92), (100, 92)], 32, wild=0.2, sway=2)
    b.blob(".", 100, 92, 13, 11, wild=0.15, over="~")
    b.blob("^", 70, 62, 10, 6, 10)
    b.blob("#", 100, 60, 8, 4)
    b.blob("^", 100, 52, 10, 5)
    b.blob("#", 37, 54, 6, 4, -40)
    b.blob("^", 30, 60, 8, 5, -40)
    b.blob("~", 100, 12, 12, 9)
    b.blob("f", 83, 18, 5, 8)
    b.blob("f", 34, 28, 7, 6)
    b.blob("^", 10, 12, 13, 9)
    b.blob("#", 5, 5, 8, 6)
    b.blob("f", 8, 60, 7, 6)
    b.blob(":", 86, 40, 7, 5)
    b.start(62, 28)
    b.start(20, 92)
    b.level()
    # Zwei Brücken über den Sund, ein Damm zur Insel
    b.road((60, 0), (60, 14))
    b.road((60, 40), (60, 52), (74, 72), (74, 92), width=3)
    b.road((74, 92), (93, 92), width=3)
    b.road((40, 92), (40, 74), (48, 60), (60, 52))
    b.road((74, 72), (100, 72))
    b.houses(84, 64, ["hh"])
    b.houses(77, 75, ["h"])
    b.houses(44, 48, ["hhh"])
    b.put("$", 76, 22)
    b.put("$", 48, 20)
    b.put("$", 74, 48)
    b.put("$", 31, 76)
    b.put("$", 32, 66)
    b.put("$", 90, 32)
    b.put("o", 50, 36)
    b.put("o", 76, 35)
    b.put("o", 20, 76)
    b.put("F", 100, 92)
    b.put("F", 55, 68)
    return b


def rangierbahnhof():
    b = Board(
        "rangierbahnhof", "Rangierbahnhof", "industrial",
        "Sechs Gleise, sechs Heere und kein Fahrplan. Zwischen den Hallen zählt, wer zuerst um die Ecke kommt.",
        (209, 193), flips="xy",
    )
    # Halden, Teiche und Gestrüpp zwischen den Werken
    b.blob("^", 28, 52, 10, 6, -40)
    b.blob("#", 22, 45, 4, 3)
    b.blob("^", 104, 20, 12, 7)
    b.blob(":", 104, 20, 7, 4, over="^.")
    b.blob("#", 104, 6, 6, 4)
    b.blob("~", 93, 45, 6, 4)
    b.blob("f", 12, 12, 12, 8)
    b.blob("f", 34, 26, 5, 7)
    b.blob("f", 91, 13, 3, 6)
    b.blob("f", 5, 66, 6, 7)
    b.blob("f", 93, 56, 6, 4)
    # Rücken die Ecken nicht zusammen, sind die Seiten für zwei Nachbarn zugleich der nächste Gegner.
    b.start(66, 28)
    b.start(20, 96)
    b.level()
    # Güterbahnhof: sechs Gleise, darüber drei Übergänge
    b.rect("g", 36, 92, 137, 2)
    b.rect("g", 62, 87, 85, 2)
    b.rect("g", 62, 82, 85, 2)
    b.road((66, 0), (66, 14))
    b.road((66, 40), (62, 56), (52, 72), width=3)
    b.road((52, 72), (52, 96), width=3, over=".~#f^:g")
    b.road((52, 72), (104, 72), width=3)
    b.road((104, 72), (104, 96), width=4, over=".~#f^:g")
    b.houses(66, 62, ["hhhh", "hHHh"])
    b.houses(82, 63, ["HH.hh", "hh"])
    b.houses(56, 75, ["Hh.hhh.hhh"])
    b.rect("P", 68, 48, 9, 9)
    b.put("$", 80, 22)
    b.put("$", 52, 20)
    b.put("$", 80, 38)
    b.put("$", 24, 79)
    b.put("$", 40, 86)
    # Näher an den Seiten als an den Ecken. Bei (40, 47) gewannen die Seiten nur 11 statt 17 von 100 Partien.
    b.put("$", 36, 54)
    b.put("o", 52, 39)
    b.put("o", 81, 9)
    b.put("o", 8, 90)
    b.put("F", 43, 64)
    b.put("B", 104, 62)
    return b


# Acht Spieler


def kohlenrevier():
    b = Board(
        "kohlenrevier", "Kohlenrevier", "industrial",
        "Acht Zechen, acht Meinungen. Mitten hindurch läuft der Kanal, und alles gehört niemandem.",
        (209, 209), turns=4, flips="x",
    )
    b.blob("~", 104, 104, 10, 10, wild=0.1)
    b.ridge("~", [(104, 94), (104, 62)], 7, wild=0.1)
    b.blob("^", 104, 44, 13, 8)
    b.blob(":", 104, 44, 8, 5, over="^.")
    b.blob("^", 63, 57, 9, 6, -45)
    b.blob("#", 54, 54, 5, 3, -45)
    b.blob("^", 14, 14, 10, 8)
    b.blob("f", 27, 27, 10, 6, -45)
    b.blob("f", 87, 65, 7, 4)
    b.blob("f", 104, 24, 7, 6)
    b.blob("#", 104, 8, 7, 4)
    b.blob(":", 76, 47, 4, 4)
    b.blob("f", 44, 5, 8, 4)
    b.start(71, 24)
    b.level()
    # Ringstraße um das Revier, Stichstraßen zu den Zechen
    b.road((80, 80), (104, 80))
    b.road((71, 33), (70, 54), (80, 80))
    b.road((54, 70), (70, 54), (104, 54))
    b.road((62, 62), (37, 37), (37, 0))
    b.houses(84, 83, ["hhhh"])
    b.houses(86, 73, ["hhHh"])
    b.houses(77, 41, ["hh"])
    b.put("$", 58, 18)
    b.put("$", 84, 31)
    b.put("$", 86, 42)
    b.put("o", 83, 10)
    b.put("o", 56, 34)
    b.put("F", 104, 60)
    return b


def vorstadtring():
    b = Board(
        "vorstadtring", "Vorstadtring", "suburb",
        "Vier Siedlungen, zwei Badeseen und Hochhäuser zwischen Parkplätzen. Acht Nachbarn, die sich nicht grüßen.",
        (225, 165), flips="xy",
    )
    # Baggersee, Wäldchen und Lärmschutzwälle
    b.blob("~", 112, 59, 10, 6, wild=0.2)
    b.blob("f", 112, 45, 11, 4)
    b.blob("^", 60, 47, 10, 4)
    b.blob("^", 52, 76, 8, 4)
    b.blob("f", 6, 80, 7, 12)
    b.blob("f", 58, 6, 7, 5)
    b.blob("f", 112, 6, 9, 5)
    b.blob("f", 80, 76, 7, 3)
    b.blob("#", 20, 80, 3, 3)
    b.blob("#", 57, 26, 3, 2.5)
    b.start(18, 50)
    b.start(82, 24)
    b.level()
    # Der Ring und die Straßen hinein
    b.road((44, 62), (44, 40), (58, 34), (112, 34), width=2)
    b.road((44, 62), (44, 82), width=2)
    b.road((0, 62), (112, 68), width=2)
    b.road((66, 0), (66, 34))
    b.road((70, 34), (70, 65))
    b.road((44, 40), (30, 26), (30, 0))
    b.road((96, 34), (96, 82))
    b.houses(73, 43, ["hhh.hhh"])
    b.houses(73, 46, ["Hhh.hhH", "h.h.h.h", "hhh.hhh"])
    b.houses(82, 37, ["hhhh"])
    b.houses(47, 52, ["hhhhhhh", "hhh.hhh"])
    b.houses(10, 66, ["hhhh.hhhh", "hh.h.hhhh"])
    b.houses(34, 10, ["hhhh", "hhhh"])
    b.houses(34, 18, ["hh.h"])
    b.rect("P", 99, 72, 11, 9)
    b.houses(111, 72, ["H", "H", "H"])
    b.put("$", 27, 60)
    b.put("$", 10, 37)
    b.put("$", 61, 72)
    b.put("$", 90, 30)
    b.put("$", 90, 13)
    b.put("$", 103, 48)
    b.put("o", 22, 36)
    b.put("o", 34, 46)
    b.put("o", 77, 38)
    b.put("o", 94, 21)
    b.put("K", 82, 82)
    b.put("F", 31, 82)
    b.put("F", 112, 45)
    return b


def kornkammer():
    b = Board(
        "kornkammer", "Kornkammer", "steppe",
        "Schwarze Erde bis zum Horizont und acht Heere darauf. Wer stehen bleibt, wird gesehen.",
        (209, 209), turns=4, flips="x",
    )

    at = b.around
    # Der Marktflecken in der Mitte, Dörfer, Wälder und Balken ringsum
    b.ridge("~", [at(58, -22.5), at(160, -22.5)], 5, wild=0.5)
    b.blob("^", *at(29, 12), 7, 5, 30)
    b.blob("f", *at(38, 22.5), 7, 4, 90)
    b.blob("f", *at(66, 22.5), 11, 6)
    b.blob("^", *at(62, -13), 6, 5)
    b.blob("^", *at(98, 22.5), 7, 9)
    b.blob("f", *at(103, -15), 7, 4, -40)
    b.blob(":", *at(50, 14), 5, 4)
    b.start(*map(round, at(80)))
    b.level()
    b.road(at(71), at(14), width=3)
    b.road(at(44.3, -22.5), at(48), at(44.3, 22.5))
    b.road(at(13, -22.5), at(14), at(13, 22.5))
    b.houses(136, 78, ["hh"])
    b.houses(127, 98, ["hh"])
    b.put("$", *at(76, -11))
    b.put("$", *at(63, 10))
    b.put("$", *at(37, -11))
    b.put("o", *at(92, 8))
    b.put("o", *at(59, -9))
    b.put("K", 104, 104)
    return b


def grossstadt():
    b = Board(
        "grossstadt", "Großstadt", "suburb",
        "Acht Heere und eine Stadt. In den Straßen zählt nicht, wer weiter schießt, sondern wer im Haus sitzt.",
        (209, 209), turns=4, flips="x",
    )
    # Stadtpark, Baggersee und Wäldchen am Rand. Beschrieben ist das Stück zwischen Osten und Nordosten.
    b.blob("f", 124, 98, 5, 4)
    b.blob("~", 186, 104, 9, 6, wild=0.2)
    b.blob("f", 201, 101, 7, 6)
    b.blob("^", 192, 16, 11, 9)
    b.blob("f", 180, 28, 8, 6, 45)
    b.blob("f", 203, 40, 6, 9)
    b.blob("#", 170, 38, 3.5, 2.5, 45)
    b.start(183, 71)
    b.level()
    # Drei Ringe und die Ausfallstraßen
    b.road((117, 104), (117, 91))
    b.road((117, 104), (174, 104), width=4)
    b.road((140, 104), (140, 68), width=3)
    b.road((166, 104), (166, 42))
    b.road((140, 68), (166, 42))
    b.road((166, 60), (208, 60))
    b.houses(121, 87, ["Hhh.hh"])
    b.houses(129, 93, ["hH", "H."])
    b.houses(144, 96, ["Hhh.hhH", "h....h"])
    b.houses(144, 86, ["hhh.hhh", "hHh.hHh"])
    b.houses(144, 76, ["hh.hhhh", "h..h.hh"])
    b.houses(153, 66, ["hh.h"])
    b.houses(169, 45, ["hhh", "h.h"])
    b.houses(170, 95, ["hh"])
    b.put("$", 196, 64)
    b.put("$", 178, 87)
    b.put("$", 186, 46)
    b.put("$", 153, 71)
    b.put("o", 197, 79)
    b.put("o", 174, 54)
    b.put("K", 104, 104)
    b.put("F", 129, 79)
    return b


def karawanenweg():
    b = Board(
        "karawanenweg", "Karawanenweg", "desert",
        "Seit tausend Jahren ziehen Händler hier entlang. Acht Heere wollen jetzt den Wegzoll.",
        (225, 165), flips="xy",
    )
    # In der Mitte die Oase, ringsum Dünen, Felsen und trockene Täler
    b.blob("~", 112, 82, 12, 7, wild=0.2)
    b.blob("f", 97, 78, 5, 5)
    b.blob("f", 112, 71, 8, 3)
    b.blob("^", 112, 46, 11, 6)
    b.blob("#", 112, 34, 7, 4)
    b.blob(":", 60, 44, 9, 5, -20)
    b.blob("^", 55, 58, 8, 4, 10)
    b.ridge("#", [(44, 10), (48, 24), (46, 32)], 6, sway=2)
    b.blob("^", 34, 14, 9, 7)
    b.blob(":", 10, 14, 11, 8)
    b.blob("#", 4, 80, 6, 7)
    b.blob(":", 60, 78, 8, 4)
    b.blob("#", 74, 58, 3.5, 2.5)
    b.blob("^", 112, 6, 10, 5)
    # Für jeden ist sein Spiegelbild der nächste Gegner. Lagen die inneren Plätze drei Zellen weiter auseinander,
    # schauten sie auf die äußeren und wurden vom Nachbarn in die Seite getroffen.
    b.start(18, 50)
    b.start(81, 22)
    b.level()
    # Der Karawanenweg quer durch, ein zweiter am Rand der Dünen
    b.road((10, 82), (94, 82), width=3)
    b.road((94, 82), (94, 66), (112, 66), width=3)
    b.road((36, 82), (36, 62), (30, 50))
    b.road((81, 32), (80, 44), (86, 60), (94, 66))
    b.road((36, 62), (62, 66), (86, 60))
    b.houses(97, 57, ["hhhh.", "h..h."])
    b.houses(80, 69, ["hhh", "h.h"])
    b.houses(65, 69, ["hh"])
    b.houses(40, 71, ["hhh"])
    b.put("$", 27, 61)
    b.put("$", 12, 25)
    b.put("$", 63, 51)
    b.put("$", 93, 30)
    b.put("$", 98, 9)
    b.put("$", 98, 47)
    b.put("o", 22, 36)
    b.put("o", 33, 46)
    b.put("o", 74, 37)
    b.put("o", 96, 21)
    b.put("F", 57, 73)
    b.put("F", 112, 58)
    return b


def hochebene():
    b = Board(
        "hochebene", "Hochebene", "alpine",
        "Oben ist Platz für ein Heer, unten warten acht. Vier Aufgänge führen hinauf, und keiner davon ist ruhig.",
        (209, 209), turns=4, flips="x",
    )
    at = b.around
    # Die Ebene mit Felskante und je zwei Nachbarn an einem Aufgang
    b.blob("^", 104, 104, 38, 38, wild=0.08)
    b.blob(".", 104, 104, 29, 29, wild=0.12, over="^")
    b.ridge("#", [at(37, -14), at(38, -2), at(37, 22.5)], 6, wild=0.3)
    # Grate trennen die Täler, vorn bleibt eine Lücke
    b.ridge("#", [at(66, 22.5), at(96, 22.5)], 8, wild=0.45)
    b.blob("^", *at(60, 22.5), 6, 6)
    b.blob("f", *at(104, 22.5), 9, 13)
    b.blob("f", *at(52, -4), 7, 4, 70)
    b.blob("~", *at(98, -22.5), 8, 6, 45)
    b.blob("f", *at(114, -22.5), 12, 7, -45)
    b.blob("^", *at(136, -22.5), 11, 8, 45)
    b.blob("f", *at(20, 0), 5, 4)
    b.start(*map(round, at(80, 3)))
    b.level()
    b.road(at(71, 3), at(52, -14), at(50, -22.5), width=2)
    b.road(at(52, -22.5), at(12, -22.5), width=3)
    b.road(at(104, 10), at(71, 3))
    b.houses(150, 88, ["hh", "h."])
    b.houses(124, 91, ["hh"])
    b.put("$", *at(95, -10))
    b.put("$", *at(63, 14))
    b.put("$", *at(24, 14))
    b.put("o", *at(93, 13))
    b.put("o", *at(64, -16.5))
    b.put("F", 104, 104)
    return b


def ALL():
    return [
        fischerdorf, alpenpass, raffinerie, dreilaendereck, dreibrunnen, containerhafen, huettenwerk, gartenstadt, oase,
        polarstation, talsperre, autobahnkreuz, schaerengarten, gipfelring, seenplatte, bernsteinkueste, salzwueste, packeis,
        rangierbahnhof, kohlenrevier, vorstadtring, kornkammer, grossstadt, karawanenweg, hochebene,
    ]


COLORS = {
    ".": (118, 132, 76), "~": (60, 110, 130), "#": (120, 116, 110), "f": (48, 78, 40), "^": (160, 160, 110),
    "=": (190, 190, 186), ":": (200, 180, 130), "h": (170, 90, 70), "H": (200, 110, 90), "P": (150, 150, 158),
    "g": (70, 60, 60), "$": (255, 220, 0), "%": (255, 220, 0), "o": (0, 0, 0), "K": (255, 255, 255), "F": (255, 0, 255),
    "E": (255, 120, 0), "B": (0, 255, 255), "R": (240, 160, 140), "T": (240, 200, 140),
}


def picture(board, folder):
    from PIL import Image, ImageDraw

    rows, big = board.rows(), 6
    image = Image.new("RGB", (board.w * big, board.h * big))
    draw = ImageDraw.Draw(image)
    for y, row in enumerate(rows):
        for x, symbol in enumerate(row):
            color = COLORS.get(symbol, (255, 0, 0))
            draw.rectangle([x * big, y * big, x * big + big - 1, y * big + big - 1], fill=color)
    for (x, y), symbol in board.fixed.items():
        w, h = SIZES[symbol]
        box = [(x - w // 2) * big, (y - h // 2) * big, (x + w // 2 + 1) * big, (y + h // 2 + 1) * big]
        draw.rectangle(box, outline=COLORS[symbol], width=2)
    for x, y in board.places:
        draw.ellipse([(x - 5) * big, (y - 5) * big, (x + 5) * big, (y + 5) * big], outline=(255, 0, 0), width=3)
    image.save(Path(folder) / f"{board.name}.png")


def main():
    words = sys.argv[1:]
    folder = None
    if "--bild" in words:
        at = words.index("--bild")
        folder = words[at + 1]
        del words[at : at + 2]
    for draw in ALL():
        if not words or draw.__name__ in words:
            try:
                board = draw()
            except ValueError as error:
                print(error)
                continue
            board.write()
            if folder:
                picture(board, folder)
            print(f"{board.name}: {board.w} × {board.h}, {len(board.places)} Startplätze")


if __name__ == "__main__":
    main()
