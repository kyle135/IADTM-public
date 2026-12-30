# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""The art of the scene 14_cabin, for sprite_engine_art.py: what is inside the submarine of the other
scenes. The rest of what the scene shows is theirs."""
import math

from sprite_engine_deep import dots
from sprite_engine_reef import LETTERS, mix, noise, sea, sign


def plate(size=64):
    """Steel plates with a seam and rivets. It repeats both ways."""
    n = noise(51)

    def f(x, y):
        wave = lambda v: 0.5 + 0.5 * math.sin(2 * math.pi * v / size)
        c = mix((86, 104, 128), (62, 78, 104), 0.5 * wave(y * 1 + 9) + 0.5 * wave(x + y))
        c = mix(c, (112, 130, 152), 0.35 * max(0.0, n((x % size) / 9, (y % size) / 1.6) - 0.55) * min(1, (x % size) / 6, (size - x % size) / 6))
        for along, across in ((x, y), (y, x)):
            d = across % size
            if d < 1.2:
                c = mix(c, (20, 26, 42), 0.75)  # the seam, and light on the edge below it
            elif d < 2.4:
                c = mix(c, (170, 190, 210), 0.45)
        for rx, ry in ((8, 8), (24, 8), (40, 8), (56, 8), (8, 24), (8, 40), (8, 56)):
            r = math.hypot(x - rx, y - ry)
            if r < 2.7:
                c = mix((196, 212, 226), (58, 70, 94), 0.5 + (x - rx + y - ry) / 5)
            elif math.hypot(x - rx - 0.8, y - ry - 0.9) < 3.4:
                c = mix(c, (20, 26, 42), 0.5)
        return tuple(c) + (1.0,)
    return dots(size, size, f, 3)


def bolt(size=14):
    """One of the brass bolts that hold the window."""
    def f(x, y):
        dx, dy = x - size / 2, y - size / 2
        r = math.hypot(dx, dy)
        if r > size / 2 - 0.5:
            return None
        if r > size / 2 - 1.8:
            return 74, 44, 24, 1.0
        if abs(dx * 0.8 + dy * 0.6) < 0.9 and r < 4:
            return 96, 58, 26, 1.0
        return tuple(mix((255, 236, 160), (176, 110, 44), 0.5 + (dx + dy) / 11)) + (1.0,)
    return dots(size, size, f, 3)


def rings(size=128):
    """The rings and the cross of a sonar's screen, white for any colour; alpha says how bright."""
    def f(x, y):
        dx, dy = x - size / 2, y - size / 2
        r = math.hypot(dx, dy)
        a = max(max(0.0, 1 - abs(r - k * 19.0) / 0.8) for k in (1, 2, 3, 4)) * 0.8
        a = max(a, 0.5 * max(0.0, 1 - min(abs(dx), abs(dy)) / 0.7))
        if min(abs(dx), abs(dy)) < 2.2 and max(abs(dx), abs(dy)) % 9.5 < 0.9:
            a = 0.8
        return 255, 255, 255, a
    return dots(size, size, f, 3)


def sweep(size=96):
    """A quarter of a circle about the upper left corner, brightest at its lower end: the sonar's beam."""
    def f(x, y):
        t = math.atan2(y, x) / (math.pi / 2)
        r = math.hypot(x, y)
        edge = 1.0 if r * (1 - t) * 1.57 < 1.2 else 0.0
        return 255, 255, 255, min(1.0, 0.62 * t ** 3 + edge) * min(1.0, max(0.0, size - r))
    return dots(size, size, f, 2)


def cone(w=64, h=48):
    """The light of a projector on the floor, going up."""
    def f(x, y):
        t = 1 - y / h                           # 0 at the lamp
        s = (x - w / 2) / (5 + (w / 2 - 6) * t)
        return 255, 255, 255, max(0.0, 1 - s * s) * (1 - t) ** 0.8 * 0.6
    return dots(w, h, f, 2)


def ahead(w=400, h=244, step=1.47, left=40, top=90):
    """What is seen of the sea through the front window, at the size it has there: so each dot has a texel
    of its own, and few reads are needed. It has 5 bits a channel, so its colours are strewn a little: no
    steps show."""
    order = (0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5)
    sw, _, sea_ = sea()
    parts = lambda at: [(i, min(i + 1, at + step) - max(i, at)) for i in range(int(at), math.ceil(at + step))]
    across = [parts(left + x * step) for x in range(w)]
    out = []
    for y in range(h):
        rows = parts(top + y * step)
        for x in range(w):
            c = [0.0, 0.0, 0.0]
            for v, p in rows:
                for u, q in across[x]:
                    dot = sea_[v * sw + u]
                    for k in range(3):
                        c[k] += dot[k] * p * q
            more = order[y % 4 * 4 + x % 4] / 2 + 0.25
            five = [min(31, int((v / step / step + more) / 255 * 31)) for v in c]
            out.append(tuple(v << 3 | v >> 2 for v in five) + (255,))
    return w, h, out


assert set("THE PORTHOLES") <= set(LETTERS)
PICTURES = {"plate": plate, "bolt": bolt, "rings": rings, "sweep": sweep, "cone": cone, "ahead": ahead,
            "sign_portholes": lambda: sign("THE PORTHOLES")}
