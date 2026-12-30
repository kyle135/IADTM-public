# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""The art of the scene 13_glow, for sprite_engine_art.py: the deep sea at night, where what is
seen gives light itself. Most of it is partly see-through: alpha says how much of a dot is there, or,
for what the scene draws with ADD, how much light it gives. White light gets its colour from TINT."""
import math
import random

from sprite_engine_reef import mix, noise

DARK = (4, 8, 26)


def dots(w, h, f, n=1):
    """f(x, y) gives (r, g, b, a) with a from 0 to 1, or None; the mean of n x n places a dot, each
    weighed by its alpha."""
    out = []
    for y in range(h):
        for x in range(w):
            got = [c for c in (f(x + (i + 0.5) / n, y + (j + 0.5) / n) for j in range(n) for i in range(n)) if c]
            a = sum(c[3] for c in got)
            if a <= 0:
                out.append((0, 0, 0, 0))
                continue
            out.append(tuple(min(255, max(0, round(sum(c[k] * c[3] for c in got) / a))) for k in range(3)) +
                       (min(255, round(255 * a / (n * n))),))
    return w, h, out


def deep():
    """The water at night, 320 x 240 for double size: moonlight from above, and rocks far away. All its
    colours lie on one way from dark to light, so that 8 bits a dot are enough."""
    m, k, rnd = noise(31), noise(32), random.Random(33)
    way = [(20, 2, 6), (28, 3, 8), (46, 5, 14), (66, 8, 29), (104, 16, 58), (210, 90, 170)]    # blue, red, green

    def f(x, y):
        d = y / 240
        c = mix((16, 58, 104), (5, 14, 46), d * 1.5) if d < 0.66 else mix((5, 14, 46), (3, 8, 28), (d - 0.66) * 3)
        a = math.atan2(x - 236, y + 60)
        ray = m(a * 15 + 40, 1.5) * m(a * 37 + 90, 7.5)
        c = mix(c, (90, 170, 210), max(0.0, ray - 0.2) * 0.9 * max(0.0, 1 - 1.25 * d) ** 1.5)
        for base, high, wide, tone in ((196, 74, 52, (8, 28, 66)), (226, 70, 31, (5, 18, 48))):
            top = base - high * (k(x / wide + base, base) - 0.3) - 6 * k(x / 7, base + 5)
            if y > top:
                c = mix(tone, (3, 9, 30), (y - top) / 60)
        blue = min(209, max(20, round(c[2] + rnd.random() - 0.5)))  # uneven, so that no steps show
        for (b1, r1, g1), (b2, r2, g2) in zip(way, way[1:]):
            if blue <= b2:
                part = (blue - b1) / (b2 - b1)
                return r1 + (r2 - r1) * part, g1 + (g2 - g1) * part, blue, 1.0
    return dots(320, 240, f)


def whale():
    """A whale that swims to the left, for a low ALPHA."""
    def lobe(x, y, ax, ay, bx, by, wide):
        """Is (x, y) in a fin from a to b, wide where it begins and pointed at its end?"""
        dx, dy = bx - ax, by - ay
        t = ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)
        side = ((x - ax) * dy - (y - ay) * dx) / math.hypot(dx, dy)
        return 0 < t < 1 and abs(side + wide * 0.8 * t * (1 - t)) < wide * (1 - t) ** 0.6 * (0.55 + 0.45 * min(1, t * 5))

    def f(x, y):
        t = (x - 4) / 268                       # 0 at the nose, 1 where the tail begins
        got = None
        if 0 < t < 1:
            mid = 62 - 22 * max(0.0, t - 0.45) ** 1.5 * 2
            up = 4 + 31 * math.sin(math.pi * t ** 0.72) ** 0.8 * (1 - 0.3 * t)
            low = 4 + 45 * math.sin(math.pi * t ** 0.56) ** 0.75 * (1 - 0.45 * t)
            nose = min(1.0, t * 16) ** 0.5
            up, low = up * nose, low * nose
            if mid - up < y < mid + low:
                s = (y - mid) / (up if y < mid else low)
                c = mix((92, 136, 196), (60, 98, 160), 0.5 - 0.5 * s) if s < 0.25 else (168, 204, 240)
                if s > 0.25 and t < 0.56 and abs((s * 9) % 1 - 0.5) < 0.16:
                    c = (84, 120, 178)          # the folds of its throat
                if abs(s - 0.25 + 0.5 * max(0.0, 0.1 - abs(t - 0.2))) < 0.03 and t < 0.3:
                    c = (30, 54, 104)
                if math.hypot(x - 66, y - 62) < 3.6:
                    c = (240, 250, 255) if math.hypot(x - 65, y - 61) < 1.3 else (12, 22, 50)
                got = c + (min(1.0, (1.0 - abs(s)) * 8),)
        if lobe(x, y, 100, 84, 150, 136, 13) or lobe(x, y, 176, 36, 200, 16, 9):
            got = (72, 112, 174, 1.0)
        if lobe(x, y, 262, 48, 318, 14, 11) or lobe(x, y, 262, 48, 316, 74, 11):
            got = (80, 122, 184, 1.0)
        return got
    return dots(324, 140, f, 2)


def beam():
    """The light of a lamp at the middle of the left side, going to the right."""
    def f(x, y):
        t, s = x / 240, (y - 60) / (5 + 50 * x / 240)
        a = max(0.0, 1 - s * s) ** 1.4 * (1 - t) ** 1.15 * min(1.0, x / 4)
        core = max(0.0, 1 - (s * 2.4) ** 2) ** 2 * (1 - t) ** 2
        return 255, 255, 255, 0.55 * a + 0.35 * core
    return dots(240, 120, f)


def halo(size=64):
    """Light round a point: bright in the middle, and far out hardly any."""
    def f(x, y):
        r = math.hypot(x - size / 2, y - size / 2) / (size / 2)
        return 255, 255, 255, max(0.0, 1 - r) ** 2.2
    return dots(size, size, f, 2)


def spark(size=16):
    def f(x, y):
        dx, dy = abs(x - size / 2) / (size / 2), abs(y - size / 2) / (size / 2)
        r = math.hypot(dx, dy)
        star = max(0.0, 1 - dx - 9 * dy) + max(0.0, 1 - dy - 9 * dx)
        return 255, 255, 255, min(1.0, max(0.0, 1 - r) ** 2.4 + 0.6 * star + (1.0 if r < 0.16 else 0.0))
    return dots(size, size, f, 3)


def ghost():
    """A jellyfish that lets through what is behind it. Grey: TINT gives it its colour."""
    def f(x, y):
        dx, dy = (x - 48) / 42, (y - 44) / 40
        if dy <= 0.08 + 0.05 * math.sin(dx * 22) and dx * dx + dy * dy < 1:
            z = math.sqrt(max(0.0, 1 - dx * dx - dy * dy))
            rim = (1 - z) ** 2
            rib = max(0.0, 1 - abs(math.sin(math.atan2(dx, 1.25 + dy) * 9)) * 5)
            shine = max(0.0, 1 - math.hypot(dx + 0.38, dy + 0.55) * 4.5)
            a = 0.20 + 0.62 * rim + 0.22 * rib * z + 0.6 * shine
            for k in range(4):                  # what is inside
                r = math.hypot(dx - 0.2 * math.cos(k * 1.571 + 0.78), (dy + 0.34) * 1.1 - 0.16 * math.sin(k * 1.571 + 0.78))
                if 0.10 < r < 0.17:
                    a += 0.34
            v = 170 + 70 * rim + 85 * shine
            return v, v, v, min(1.0, a) * min(1.0, (1 - dx * dx - dy * dy) * 14)
        best = 0.0
        for i in range(9):
            t = (y - 44) / (112 - 9 * abs(i - 4) + 7 * (i % 2))
            if not 0 < t < 1:
                continue
            at = 48 + (i - 4) * 8.2 + 7 * t * math.sin(y / 11 + i * 1.7)
            wide = (3.4 if i in (3, 4, 5) else 1.5) * (1.15 - t)
            if i in (3, 4, 5):
                at += 1.6 * math.sin(y * 0.9 + i)
            best = max(best, max(0.0, 1 - abs(x - at) / wide) ** 0.6 * (1 - t) ** 0.8 * 0.62)
        return (190, 190, 190, best) if best > 0 else None
    return dots(96, 160, f, 2)


def soap(size=48):
    """A bubble: a bright rim, a window's light in it, and nearly nothing between."""
    def f(x, y):
        dx, dy = (x - size / 2) / (size / 2), (y - size / 2) / (size / 2)
        r = math.hypot(dx, dy)
        if r > 1:
            return None
        rim = max(0.0, 1 - abs(r - 0.93) / 0.075)
        inner = max(0.0, 1 - abs(r - 0.76) / 0.10) * max(0.0, dx + dy) * 0.6
        shine = max(0.0, 1 - math.hypot(dx + 0.36, dy + 0.42) / 0.20) ** 0.5
        c = mix((120, 200, 255), (255, 190, 240), 0.5 + 0.5 * math.sin(3 * math.atan2(dy, dx) + 4 * r))
        c = mix(c, (255, 255, 255), max(shine, rim * 0.5))
        return tuple(c) + (min(1.0, 0.08 + 0.75 * rim + inner + shine),)
    return dots(size, size, f, 3)


def angler():
    """A fish that carries a lamp, 150 x 112; it looks to the left. The lamp is at (21, 19)."""
    curve = lambda t, a, b, c: a * (1 - t) ** 2 + 2 * b * t * (1 - t) + c * t * t
    rod = [(curve(i / 60, 23, 44, 76), curve(i / 60, 16, -16, 36)) for i in range(61)]

    def f(x, y):
        cx, cy = 80, 66
        dx, dy = (x - cx) / 48, (y - cy) / 38
        body = abs(dx) ** 2.2 + abs(dy) ** 2.1
        if math.hypot(x - 21, y - 19) < 5.5:
            return mix((255, 255, 236), (150, 250, 220), math.hypot(x - 21, y - 19) / 5.5) + (1.0,)
        if min(math.hypot(x - a, y - b) for a, b in rod) < 1.6:
            return 132, 108, 168, 1.0
        # the mouth, open, and its teeth
        jaw = (x - 30) / 44
        if body < 1 and 0 < jaw < 1:
            top, bottom = 60 - 9 * (1 - jaw), 68 + 15 * (1 - jaw) ** 0.8
            if top < y < bottom:
                up = (x * 0.17) % 1
                if y < top + 11 * (1 - abs(2 * up - 1)) * (1 - 0.6 * jaw) or y > bottom - 10 * (1 - abs(2 * ((up + 0.5) % 1) - 1)) * (1 - 0.6 * jaw):
                    return 236, 246, 238, 1.0
                return 60, 10, 38, 1.0
            if top - 3 < y < bottom + 3:
                return 168, 96, 150, 1.0
        e = math.hypot(x - 67, y - 45)          # the eye
        if e < 10:
            if math.hypot(x - 63, y - 42) < 2.4:
                return 255, 255, 255, 1.0
            return ((16, 14, 34) if e < 4.8 else (255, 224, 90) if e < 8.4 else (36, 24, 60)) + (1.0,)
        if body < 1:
            light = 0.55 - 0.45 * dx - 0.5 * dy
            c = mix((44, 30, 78), (140, 92, 168), light)
            if math.hypot((x * 0.9) % 13 - 6, (y + 5 * int(x * 0.9 / 13)) % 12 - 6) < 1.7:
                c = mix(c, (110, 240, 230), 0.8)
            if math.hypot((x - 96) / 13, (y - 72) / 9) < 1:
                c = mix(c, (190, 120, 200), 0.65 if math.sin((y - 72) * 1.3 - (x - 96) * 0.2) > -0.2 else 0.3)
            return tuple(mix(c, (20, 12, 44), max(0.0, body - 0.86) * 5)) + (1.0,)
        t = (x - 122) / 26                      # fins: the light goes through them
        if 0 < t < 1 and abs(y - 64) < 9 + 25 * t:
            ray = 0.5 + 0.5 * math.sin((y - 64) / (9 + 25 * t) * 14)
            return mix((170, 90, 180), (90, 60, 150), t) + (0.35 + 0.4 * ray,)
        if 74 < x < 118 and 12 < y < 40:
            t = (x - 74) / 44
            if y > 34 - 22 * math.sin(math.pi * t ** 1.4):
                ray = 0.5 + 0.5 * math.sin(t * 26)
                return mix((170, 90, 180), (100, 60, 150), t) + (0.35 + 0.4 * ray,)
        return None
    return dots(150, 112, f, 3)


# Tubes of neon: each letter's strokes on a grid of 4 x 6, drawn round
STROKES = {
    "D": [[(0, 0), (0, 6), (2, 6), (3.4, 5), (4, 3.6), (4, 2.4), (3.4, 1), (2, 0), (0, 0)]],
    "E": [[(4, 0), (0, 0), (0, 6), (4, 6)], [(0, 3), (3.2, 3)]],
    "P": [[(0, 6), (0, 0), (2.6, 0), (3.7, 0.6), (4, 1.6), (3.7, 2.7), (2.6, 3.3), (0, 3.3)]],
    "G": [[(3.9, 1.2), (3.2, 0.3), (2, 0), (0.8, 0.4), (0.1, 1.6), (0, 3), (0.1, 4.4), (0.8, 5.6), (2, 6), (3.2, 5.7),
           (4, 4.8), (4, 3.3), (2.4, 3.3)]],
    "L": [[(0, 0), (0, 6), (3.8, 6)]],
    "O": [[(2, 0), (0.8, 0.4), (0.1, 1.6), (0, 3), (0.1, 4.4), (0.8, 5.6), (2, 6), (3.2, 5.6), (3.9, 4.4), (4, 3),
           (3.9, 1.6), (3.2, 0.4), (2, 0)]],
    "W": [[(0, 0), (0.9, 6), (2, 2), (3.1, 6), (4, 0)]],
}


def far(letter, x, y):
    """How far (x, y) is from the letter's strokes."""
    best = 99.0
    for line in STROKES[letter]:
        for (ax, ay), (bx, by) in zip(line, line[1:]):
            dx, dy = bx - ax, by - ay
            t = min(1, max(0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
            best = min(best, math.hypot(x - ax - t * dx, y - ay - t * dy))
    return best


def tube(letter):
    """The tube itself, 48 x 64: nearly white, for any colour."""
    def f(x, y):
        d = far(letter, (x - 8) / 8, (y - 8) / 8) * 8
        return 255, 255, 255, max(0.0, min(1.0, 3.1 - d)) * (1 - 0.12 * min(d, 3))
    return dots(48, 64, f, 3)


def tube_light(letter):
    """Its light on the water, 44 x 52 for double size."""
    def f(x, y):
        d = far(letter, (x - 14) / 4, (y - 14) / 4) * 4
        return 255, 255, 255, 0.8 * max(0.0, 1 - d / 13) ** 2.4
    return dots(44, 52, f, 2)


# An anemone in few colours: its stems cover, and in the same texture the light at their tips is added
LAMP = [tuple(round(v * k) for v in (70, 220, 190)) for k in (1.0, 0.8, 0.64, 0.5, 0.38, 0.28, 0.19, 0.12, 0.07, 0.03)]


def anemone(w=88, h=72):
    rnd = random.Random(12)
    stems = [((i - 5) * 1.0, rnd.uniform(0.62, 0.98), rnd.uniform(0, 6)) for i in range(11)]
    tips = [(w / 2 + s * 6.6 * l, h - 4 - (h - 18) * l * (1 - 0.012 * s * s)) for s, l, _ in stems]

    def f(x, y):
        for (s, l, p), (tx, ty) in zip(stems, tips):
            t = (h - y) / (h - ty)
            if 0 <= t <= 1:
                at = w / 2 + s * 2 + (tx - w / 2 - s * 2) * t ** 1.6 + 2.2 * math.sin(math.pi * t) * math.sin(t * 5 + p)
                if abs(x - at) < 2.6 - 1.2 * t:
                    return ((110, 60, 130) if x < at else (64, 34, 92)) + (1.0,)
        if math.hypot((x - w / 2) / 17, (y - h) / 9) < 1:
            return (64, 34, 92) + (1.0,)
        light = max(max(0.0, 1 - math.hypot(x - tx, y - ty) / 13) for tx, ty in tips)
        level = int((1 - light) * len(LAMP))
        return LAMP[level] + (1.0,) if level < len(LAMP) else None
    return dots(w, h, f)


PICTURES = {
    "deep": deep, "whale": whale, "beam": beam, "halo": halo, "spark": spark, "ghost": ghost, "soap": soap,
    "angler": angler, "anemone": anemone,
    **{f"tube_{c}": lambda c=c: tube(c) for c in STROKES},
    **{f"tubelight_{c}": lambda c=c: tube_light(c) for c in STROKES},
}
