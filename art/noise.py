#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Erzeugt game/assets/textures/noise.webp: vier unabhängige, nahtlos kachelbare Lagen Rauschen.

Braucht numpy und Pillow.
"""
import pathlib

import numpy
from PIL import Image

SIZE = 512
random = numpy.random.default_rng(2000)


def layer(slope):
    """Rauschen mit der Leistung 1/f^slope, gleichmäßig auf 0 bis 1 verteilt."""
    frequency = numpy.hypot(*numpy.meshgrid(numpy.fft.fftfreq(SIZE), numpy.fft.fftfreq(SIZE)))
    frequency[0, 0] = 1.0
    spectrum = numpy.fft.fft2(random.normal(size=(SIZE, SIZE))) / frequency ** (slope / 2.0)
    spectrum[0, 0] = 0.0
    values = numpy.fft.ifft2(spectrum).real
    values /= values.std()
    return numpy.clip(0.5 + values / 5.0, 0.0, 1.0)


channels = numpy.stack([layer(slope) for slope in (3.4, 3.0, 2.6, 3.4)], axis=-1)
target = pathlib.Path(__file__).resolve().parent.parent / "game/assets/textures/noise.webp"
Image.fromarray((channels * 255).astype("uint8"), "RGBA").save(target, lossless=True, exact=True)
