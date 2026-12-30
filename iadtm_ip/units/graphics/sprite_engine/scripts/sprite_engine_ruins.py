# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""The art of the scene 16_ruins, for sprite_engine_art.py: a temple under water in three layers, as another
unit's tile planes would give them: arches far away, the columns, and what grows in front. None of it is a
sprite: the scene has it come in as its background, each layer with a priority. The sprites are the
other scenes'."""
import math
import random

from sprite_engine_reef import LETTERS, NIGHT, mix, noise, sign

LETTERS.update({"K": "10001 10010 10100 11000 10100 10010 10001"})
W, H = 640, 480
FLOOR = 408                                     # where the columns stand


def layer(f, line):
    """f(x, y) gives a colour or None, one dot at a time; darker at the edge of what is there."""
    got = [[f(x + 0.5, y + 0.5) for x in range(W)] for y in range(H)]
    out = []
    for y in range(H):
        for x in range(W):
            c = got[y][x]
            if c is None:
                out.append((0, 0, 0, 0))
                continue
            edge = any(0 <= x + a < W and 0 <= y + b < H and got[y + b][x + a] is None
                       for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            c = mix(c, NIGHT, line) if edge else c
            out.append(tuple(min(255, max(0, round(v))) for v in c) + (255,))
    return W, H, out


def far():
    """A long arcade in the haze: the further down, the bluer. Two of its arches have fallen in."""
    n = noise(61)

    def f(x, y):
        pitch, top = 80, 176
        i = int((x + 24) // pitch)
        u = (x + 24) % pitch - pitch / 2
        broken = {2: 262, 5: 236}.get(i)
        ragged = 14 * n(x / 9, 3.0) + 8 * n(x / 3, 8.0)
        if broken and y < broken + ragged:
            return None
        if y < top or y > 372:
            return None
        if y < top + 9:                         # cornice
            tone = 0.0
        elif y < top + 30:
            tone = 0.25 if (x // 13 + (y - top - 9) // 11) % 2 else 0.32
        else:
            arch = math.hypot(u, max(0.0, 258 - y)) if y < 258 else abs(u)
            if arch < 27:
                return None                     # through the arch
            tone = 0.1 if arch < 31 else 0.38 + 0.1 * ((y // 14) % 2)
        c = mix((92, 172, 196), (38, 104, 156), tone * 1.6)
        c = mix(c, (24, 82, 136), 0.55 * (y - top) / 190)
        return mix(c, (14, 60, 110), 0.35 * n(x / 6, y / 6))
    return layer(f, 0.18)


# Where each column stands, how high it still is, and how wide
COLUMNS = ((92, 92, 27), (236, 92, 27), (380, 92, 27), (524, 214, 27))


def near():
    """Four columns with their beam, in the light; the last one has broken off, and a piece of it lies there."""
    n, k = noise(62), noise(63)

    def stone(x, y, light):
        c = mix((250, 232, 190), (122, 104, 112), 1 - light)
        c = mix(c, (96, 92, 118), 0.55 * max(0.0, n(x / 7, y / 7) - 0.45))
        if abs(k(x / 17, y / 23) - 0.5) < 0.012:    # cracks
            c = mix(c, NIGHT, 0.55)
        moss = k(x / 11 + 40, y / 15) - 0.62 + 0.22 * (y - 250) / 170
        return mix(c, (58, 134, 92), min(0.8, 6 * moss)) if moss > 0 else c

    def shaft(u, wide):                         # how light it is across a column with flutes
        t = u / wide
        flute = 0.5 + 0.5 * math.cos(9 * math.asin(max(-1.0, min(1.0, t))) * 1.6)
        return max(0.05, 0.92 - 0.55 * abs(t + 0.35) ** 1.6 - 0.24 * (1 - flute))

    def f(x, y):
        if 60 <= y < 92 and x < 436 - 16 * n(3.0, y / 6) - 10 * n(9.0, y / 2.5):   # the beam
            if y < 66 or 86 <= y:
                return stone(x, y, 0.95 if y < 66 else 0.5)
            if (x % 36) < 13:                   # three bars and a gap
                return stone(x, y, 0.35 if x % 36 % 5 < 1.6 else 0.8)
            return stone(x, y, 0.62)
        for cx, top, wide in COLUMNS:
            u = x - cx
            if top > 92:
                if y < top + 16 * n(x / 7, 5.0) + 7 * n(x / 2.5, 2.0):
                    continue
            elif top <= y < top + 10:           # its capital
                if abs(u) < wide + 12:
                    return stone(x, y, 0.9 - 0.3 * (y > top + 7))
                continue
            elif y < top + 24:
                if abs(u) < wide + 11 - 0.09 * (y - top - 8) ** 2:
                    return stone(x, y, max(0.1, 0.8 - 0.5 * abs(u / wide + 0.3)))
                continue
            if y < FLOOR - 18:
                if abs(u) < wide:
                    joint = (y - 116) % 62 < 1.6
                    return stone(x, y, shaft(u, wide) * (0.45 if joint else 1))
            elif y < FLOOR:                     # and its foot
                if abs(u) < wide + (6 if y < FLOOR - 9 else 11):
                    return stone(x, y, max(0.15, 0.85 - 0.45 * abs(u / wide + 0.3) - 0.2 * ((y - FLOOR + 18) % 9 > 7)))
        dx, dy = x - 596, y - 384               # the piece that lies beside it
        a, b = dx * 0.96 + dy * 0.28, dy * 0.96 - dx * 0.28
        if abs(a) < 34 and abs(b) < 23:
            return stone(x, y, shaft(b * 1.15, 27) if a > -26 else 0.75)
        if FLOOR <= y < FLOOR + 14:             # two steps
            return stone(x, y, 0.9 if y < FLOOR + 3 else 0.55)
        if y >= FLOOR + 14:
            return stone(x, y, 0.8 if y < FLOOR + 18 else max(0.2, 0.5 - (y - FLOOR - 18) / 160))
        return None
    return layer(f, 0.6)


def front():
    """What is nearest, dark against the light: rocks along the bottom, and sea grass that grows on them."""
    n, rnd = noise(64), random.Random(65)

    def rock(x):
        return 446 - 26 * n(x / 60, 1.0) - 8 * n(x / 13, 4.0)

    blades = []
    for middle, count, high in ((22, 12, 230), (152, 9, 74), (318, 9, 66), (560, 9, 84), (624, 9, 210)):
        for _ in range(count):
            foot = middle + rnd.uniform(-32, 32)
            blades.append((foot, rock(foot) + 5, high * rnd.uniform(0.55, 1.0), rnd.uniform(3.2, 5.6),
                           rnd.uniform(0, 6.3), rnd.uniform(4, 11), rnd.random()))

    def f(x, y):
        best = None
        for foot, low, high, wide, phase, sway, shade in blades:
            t = (low - y) / high
            if not 0 <= t <= 1:
                continue
            u = x - foot - sway * math.sin(phase + 3.6 * t) * (0.3 + t)
            if abs(u) < wide * (1 - t) ** 0.45:
                c = mix((16, 74, 74), (34, 128, 92), 0.6 * shade + 0.4 * t)
                best = mix(c, (112, 196, 120), 0.5) if u < -wide * 0.25 * (1 - t) else c
        if best:
            return best
        top = rock(x)
        if y < top:
            return None
        c = mix((52, 60, 96), (16, 22, 52), (y - top) / 34)
        c = mix(c, (24, 28, 60), 0.8 * max(0.0, n(x / 9, y / 6) - 0.4))
        return mix(c, (150, 170, 190), 0.45) if y < top + 2.5 else c
    return layer(f, 0.35)


PICTURES = {"ruins_far": far, "ruins_near": near, "ruins_front": front, "sign_hide": lambda: sign("HIDE AND SEEK")}
