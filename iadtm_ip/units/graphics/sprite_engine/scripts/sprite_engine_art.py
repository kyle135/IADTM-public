#!/usr/bin/env python3
# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""Draws the pictures the scenes in hvl/scenes use, as BMP files. All of it is made here, from
formulas and from the letters below; nothing is taken from a game.

  python3 sprite_engine_art.py DIRECTORY
"""
import math
import os
import random
import struct
import sys

import sprite_engine_cabin
import sprite_engine_deep
import sprite_engine_reef
import sprite_engine_ruins
import sprite_engine_treasure

# A small robot, one letter a dot: . clear, k outline, b body, d body in shade, w eye, p pupil,
# y lamp, g grey, s sole
ROBOT = """
...........kk...........
..........kyyk..........
..........kyyk..........
...........kk...........
......kkkkkkkkkkkk......
.....kbbbbbbbbbbbdk.....
....kbbbbbbbbbbbbbdk....
....kbkkkkbbbkkkkbdk....
....kbkwwkbbbkwwkbdk....
....kbkwpkbbbkwpkbdk....
....kbkkkkbbbkkkkbdk....
....kbbbbbbbbbbbbbdk....
....kbbkgkgkgkgkbbdk....
.....kdddddddddddkk.....
......kkkkkkkkkkkk......
...kk..kbbbbbbbdk..kk...
..kgbkkbbbyybbbbdkkbgk..
..kgbbbbbbyybbbbdbbbgk..
...kkkkbbbbbbbbbdkkkk...
......kbbbbbbbbbdk......
......kkkkkkkkkkkk......
.......kgk....kgk.......
......kssskk.kssskk.....
......kkkkkk.kkkkkk.....
"""
ROBOT_COLORS = {"k": 0x1A1C2C, "b": 0x38B0C8, "d": 0x247890, "w": 0xF4F4F4, "p": 0x1A1C2C, "y": 0xFFCD40,
                "g": 0x94A0B4, "s": 0xB04050}


def write_bmp(path, w, h, dots):
    """dots: (r, g, b, a) of 0 to 255, top row first; 32 bits a dot."""
    head = struct.pack("<2sIHHI", b"BM", 54 + 4 * w * h, 0, 0, 54)
    head += struct.pack("<IiiHHIIiiII", 40, w, h, 1, 32, 0, 4 * w * h, 2835, 2835, 0, 0)
    rows = [b"".join(bytes((b, g, r, a)) for r, g, b, a in dots[y * w:(y + 1) * w]) for y in range(h - 1, -1, -1)]
    with open(path, "wb") as f:
        f.write(head + b"".join(rows))


def rgb(c, a=255):
    return c >> 16 & 255, c >> 8 & 255, c & 255, a


def between(p, q, t):
    t = min(1.0, max(0.0, t))
    return tuple(round(a + (b - a) * t) for a, b in zip(p, q))


def shape(w, h, f, n=4):
    """f(x, y) gives (r, g, b) or None; n x n places a dot are taken, and alpha is their share."""
    out = []
    for y in range(h):
        for x in range(w):
            got = [f(x + (i + 0.5) / n, y + (j + 0.5) / n) for j in range(n) for i in range(n)]
            got = [c for c in got if c]
            out.append(tuple(round(sum(c[k] for c in got) / len(got)) for k in range(3)) +
                       (round(255 * len(got) / (n * n)),) if got else (0, 0, 0, 0))
    return w, h, out


def robot(eyes=True):
    rows = ROBOT.split()
    if not eyes:                                # a blink
        rows = [r.replace("kwwk", "kbbk").replace("kwpk", "kkkk") for r in rows]
    return len(rows[0]), len(rows), [rgb(ROBOT_COLORS[c]) if c != "." else (0, 0, 0, 0) for r in rows for c in r]


def gear():
    def f(x, y):
        dx, dy = x - 32, y - 32
        r, t = math.hypot(dx, dy), math.atan2(dy, dx)
        edge = 25 + 5 * max(-1, min(1, 3 * math.cos(8 * t)))
        if r > edge or r < 7:
            return None
        if any(math.hypot(dx - 15.5 * math.cos(a), dy - 15.5 * math.sin(a)) < 4.2 for a in
               (k * math.pi / 3 for k in range(6))):
            return None
        light = 0.5 - (dx + dy) / 90 + (0.25 if 21 < r < 23 or 8 < r < 10 else 0)
        # one red mark, to see which way it is turned
        return between((150, 30, 30), (255, 110, 90), light) if abs(t + math.pi / 2) < 0.12 and r > 20 else \
            between((96, 78, 60), (244, 214, 150), light)
    return shape(64, 64, f)


def card():
    """Fine lines, a checker, letters' worth of corners: what scaling does to detail."""
    out = []
    for y in range(32):
        for x in range(32):
            if x in (0, 31) or y in (0, 31):
                c = 0xFFFFFF
            elif y < 11:
                c = 0xFFFFFF if x % 2 else 0x202020
            elif y < 21:
                c = (0xE04040, 0xF0C030, 0x40C060, 0x4080F0)[(x - 1) * 4 // 30]
            else:
                c = 0xFFFFFF if (x // 2 + y // 2) % 2 else 0x203060
            out.append(rgb(c))
    return 32, 32, out


def ball(color, size=64):
    def f(x, y):
        dx, dy = (x - size / 2) / (size / 2 - 1), (y - size / 2) / (size / 2 - 1)
        if dx * dx + dy * dy > 1:
            return None
        z = math.sqrt(1 - dx * dx - dy * dy)
        light = max(0.0, -0.45 * dx - 0.6 * dy + 0.66 * z)
        c = between((0, 0, 0), color, 0.25 + 0.75 * light)
        return between(c, (255, 255, 255), light ** 24)
    return shape(size, size, f, 3)


def glow(size=64):
    out = []
    for y in range(size):
        for x in range(size):
            r = math.hypot(x + 0.5 - size / 2, y + 0.5 - size / 2) / (size / 2)
            out.append((255, 255, 255, round(255 * max(0.0, 1 - r) ** 2)))
    return size, size, out


def light(size=64):
    """The glow for ADD: opaque, and its colour goes to black. Black adds nothing, so it needs no
    alpha, and in a palette it has more levels than the 16 an entry's alpha has."""
    out = []
    for y in range(size):
        for x in range(size):
            r = math.hypot(x + 0.5 - size / 2, y + 0.5 - size / 2) / (size / 2)
            v = round(255 * max(0.0, 1 - r) ** 2)
            out.append((v, v, v, 255))
    return size, size, out


def tile():
    """16 x 16 of ground that repeats sideways."""
    rnd, out = random.Random(3), []
    for y in range(16):
        for x in range(16):
            c = (70, 150, 70) if y < 3 + (x % 5 == 0) else between((122, 84, 56), (84, 56, 44), y / 15)
            k = rnd.choice((-8, 0, 0, 8))
            out.append(tuple(max(0, min(255, v + k)) for v in c) + (255,))
    return 16, 16, out


def cloud():
    puffs = [(20, 26, 13), (36, 20, 17), (54, 25, 14), (68, 29, 9), (10, 30, 8)]

    def f(x, y):
        if y > 36 or not any(math.hypot(x - a, y - b) < r for a, b, r in puffs):
            return None
        return between((255, 255, 255), (196, 212, 236), (y - 8) / 28)
    return shape(80, 40, f, 3)


def burst():
    """Four animation frames, one below the other."""
    out = []
    for k in range(4):
        rnd = random.Random(5)
        sparks = [(rnd.random() * 2 * math.pi, 0.5 + rnd.random() / 2, 3 + 3 * rnd.random()) for _ in range(22)]

        def f(x, y):
            c = None
            for a, d, r in sparks:
                far = (5 + 7 * k) * d
                size = r * (1.2, 1.3, 1.0, 0.5)[k]
                if math.hypot(x - 32 - far * math.cos(a), y - 32 - far * math.sin(a)) < size:
                    c = between((255, 244, 180), (232, 84, 32), far / 20)
            return c
        out += shape(64, 64, f, 3)[2]
    return 64, 256, out


def hills():
    """A 320 x 240 evening behind everything."""
    rnd = random.Random(11)
    stars = {(rnd.randrange(320), rnd.randrange(90)): rnd.randrange(80, 200) for _ in range(70)}
    ridge = [(150, 26, 0.018, 0.3, (92, 74, 130)), (172, 18, 0.031, 2.0, (62, 56, 108)),
             (196, 14, 0.047, 4.1, (36, 44, 80))]
    out = []
    for y in range(240):
        sky = between((26, 28, 66), (244, 144, 110), (y / 170) ** 1.5)
        for x in range(320):
            c = sky
            if (x, y) in stars:
                c = between(c, (255, 255, 255), stars[x, y] / 255)
            r = math.hypot(x + 0.5 - 236, y + 0.5 - 118)
            c = between((255, 236, 176), c, (r - 22) / 1.5) if r < 24 else between(c, (255, 210, 150), 0.5 - r / 160)
            for base, high, k, p, color in ridge:
                top = base - high * (math.sin(k * x + p) + 0.4 * math.sin(2.7 * k * x + 2 * p))
                if y + 0.5 > top:
                    c = between(c, between(color, (20, 24, 48), (y - top) / 90), y + 0.5 - top)
            out.append(c + (255,))
    return 320, 240, out


def stripes():
    """A background that shows what a blend does: 16 rows a band, dark to light and coloured."""
    band = (0x101018, 0x404048, 0x8080A0, 0xD8D8E8, 0x802020, 0x208040, 0x204080, 0xC0A030)
    out = []
    for y in range(64):
        for x in range(8):
            out.append(rgb(band[y // 8]))
    return 8, 64, out


PICTURES = {"robot": robot, "robot_blink": lambda: robot(False), "gear": gear, "card": card,
            "ball": lambda: ball((60, 130, 255)), "ball_red": lambda: ball((240, 70, 60)), "glow": glow, "light": light,
            "tile": tile, "cloud": cloud, "burst": burst, "hills": hills, "stripes": stripes}
PICTURES.update(sprite_engine_reef.PICTURES)
PICTURES.update(sprite_engine_deep.PICTURES)
PICTURES.update(sprite_engine_cabin.PICTURES)
PICTURES.update(sprite_engine_treasure.PICTURES)
PICTURES.update(sprite_engine_ruins.PICTURES)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    os.makedirs(sys.argv[1], exist_ok=True)
    for name, make in PICTURES.items():
        write_bmp(os.path.join(sys.argv[1], name + ".bmp"), *make())


if __name__ == "__main__":
    main()
