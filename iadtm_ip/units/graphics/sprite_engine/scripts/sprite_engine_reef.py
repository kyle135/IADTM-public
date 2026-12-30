# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""The art of the scenes 10_reef, 11_loop and 12_smooth, for sprite_engine_art.py: a robot in a small submarine
over a coral reef, and the water and sand, both repeating, that it loops the loop in. Made here from
formulas, with every dot either opaque or clear."""
import math
import random

NIGHT = (10, 22, 52)                            # what outlines go towards


def mix(p, q, t):
    t = min(1.0, max(0.0, t))
    return tuple(a + (b - a) * t for a, b in zip(p, q))


def noise(seed):
    """Smooth noise from 0 to 1 over (x, y)."""
    rnd = random.Random(seed)
    grid = [rnd.random() for _ in range(4096)]

    def f(x, y):
        i, j = math.floor(x), math.floor(y)
        s, t = x - i, y - j
        s, t = s * s * (3 - 2 * s), t * t * (3 - 2 * t)
        g = lambda a, b: grid[(a * 57 + b * 131) & 4095]
        return ((g(i, j) * (1 - s) + g(i + 1, j) * s) * (1 - t) +
                (g(i, j + 1) * (1 - s) + g(i + 1, j + 1) * s) * t)
    return f


def paint(w, h, f, line=0.62, n=2):
    """f(x, y) gives a colour or None. A dot is opaque where more than half of it is, and darker at
    the edge of what is opaque."""
    dots = []
    for y in range(h):
        for x in range(w):
            got = [c for c in (f(x + (i + 0.5) / n, y + (j + 0.5) / n) for j in range(n) for i in range(n)) if c]
            dots.append(tuple(sum(c[k] for c in got) / len(got) for k in range(3)) if 2 * len(got) > n * n else None)
    out = []
    for y in range(h):
        for x in range(w):
            c = dots[y * w + x]
            if c is None:
                out.append((0, 0, 0, 0))
                continue
            edge = any(not (0 <= x + a < w and 0 <= y + b < h) or dots[(y + b) * w + x + a] is None
                       for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            c = mix(c, NIGHT, line) if edge else c
            out.append(tuple(min(255, max(0, round(v))) for v in c) + (255,))
    return w, h, out


def sea():
    """The water behind it all: light from above, far rocks, sand."""
    n, m, k = noise(1), noise(2), noise(3)
    out = []
    for y in range(480):
        for x in range(640):
            d = y / 480
            c = mix((58, 190, 214), (18, 84, 150), d * 1.7) if d < 0.59 else mix((18, 84, 150), (12, 48, 104), (d - 0.59) * 2.4)
            # shafts of light, from a place above the picture
            a = math.atan2(x - 410, y + 170)
            shaft = n(a * 17 + 40, 1.5) * n(a * 41 + 90, 7.5)
            c = mix(c, (196, 246, 236), max(0.0, shaft - 0.16) * 1.5 * (1 - d) ** 1.3)
            if y < 26:                          # the surface from below
                s = math.sin(x * 0.05 + 5 * m(x / 40, y / 9)) * 0.5 + 0.5
                c = mix(c, (226, 252, 244), s * s * (1 - y / 26) * 0.75)
            for base, high, wide, tone in ((330, 120, 95, (34, 112, 166)), (378, 104, 62, (24, 84, 138)),
                                           (420, 78, 41, (17, 62, 112))):
                top = base - high * (m(x / wide + base, base) - 0.35) - 8 * m(x / 9, base + 5)
                if y > top:
                    c = mix(tone, (12, 46, 96), (y - top) / 150)
                    if y < top + 3:
                        c = mix(c, (120, 200, 214), 0.25)
            floor = 424 + 9 * math.sin(x / 71 + 1) + 5 * math.sin(x / 29)
            if y > floor:
                f = (y - floor) / (480 - floor)
                wave = math.sin((y - floor) * (1.15 - 0.55 * f) + 3 * m(x / 47, y / 21) + math.sin(x / 33))
                c = mix((150, 158, 150), (226, 200, 146), f * 1.3)
                c = mix(c, (92, 112, 130), 0.24 - 0.24 * wave)
                c = mix(c, (255, 244, 206), max(0.0, k(x / 13, y / 5) - 0.68) * 1.6)
                c = mix((60, 104, 140), c, 0.35 + f * 1.6)
            out.append(tuple(min(255, max(0, round(v))) for v in c) + (255,))
    return 640, 480, out


# A fish in fifteen colours: the scene gives each kind of fish its own bank of them
FISH = {"back": 0, "upper": 1, "side": 2, "lower": 3, "belly": 4, "bar": 5, "bar2": 6, "fin": 7, "fin2": 8,
        "fin3": 9, "edge": 10, "white": 11, "pupil": 12, "shine": 13, "cheek": 14}


def fish_colors(body, belly, bar, fin):
    dark = lambda c, t: mix(c, NIGHT, t)
    return [dark(body, 0.45), dark(body, 0.2), body, mix(body, belly, 0.55), belly, bar, dark(bar, 0.35),
            dark(fin, 0.4), fin, mix(fin, (255, 255, 255), 0.35), mix(body, NIGHT, 0.82), (255, 255, 255),
            (14, 18, 34), mix(body, (255, 255, 255), 0.62), dark(belly, 0.25)]


def fish(w, h, kind, colors):
    """Looks to the left. kind: 0 round with bars, 1 long with a stripe, 2 tall with long fins."""
    cy = h / 2
    long_, tall = ((0.70, 0.35), (0.76, 0.27), (0.62, 0.30))[kind]
    bx, by = w * long_ / 2, h * tall
    cx = bx + 1

    def part(x, y):
        dx, dy = (x - cx) / bx, (y - cy) / by
        r = abs(dx) ** 2.1 + abs(dy) ** (2.0 + 0.5 * max(0, dx))
        e = math.hypot(x - cx + bx * 0.56, y - cy + by * 0.18)
        eye = max(2.0, by * 0.24)
        if e < eye:
            if math.hypot(x - cx + bx * 0.60, y - cy + by * 0.26) < eye * 0.3:
                return "shine" if eye > 3 else "white"
            return "pupil" if e < eye * 0.62 else "white"
        if r < 1:                               # the body
            if r > 0.9 and dy > -0.6:
                return "edge" if r > 0.95 else "cheek"
            fin = math.hypot((x - cx - bx * 0.12) / (bx * 0.26), (y - cy - by * 0.26) / (by * 0.24))
            if fin < 1 and x > cx - bx * 0.1:
                return "fin3" if fin < 0.45 else "fin" if fin > 0.8 else "fin2"
            if kind == 0 and any(abs(dx - at - 0.12 * dy * dy) < wide for at, wide in ((-0.22, 0.09), (0.28, 0.11), (0.74, 0.07))):
                return "bar" if dy < 0.25 else "bar2"
            if kind == 1 and abs(dy + 0.05 + 0.12 * math.sin(3 * dx)) < 0.17 and dx > -0.42:
                return "bar" if dy < 0 else "bar2"
            if kind == 2 and abs(dx - 0.1 + 0.35 * dy) < 0.10 or kind == 2 and abs(dx - 0.55 + 0.35 * dy) < 0.08:
                return "bar" if dy < 0.2 else "bar2"
            if -0.72 < dy < -0.5 and -0.5 < dx < 0.3:
                return "shine"
            # scales
            s = 0.10 * math.sin(x * 1.9 + (int(y / 2) % 2) * 1.6) * math.sin(y * 1.6)
            return ("back", "upper", "side", "lower", "belly")[min(4, max(0, int((dy + s + 0.95) * 2.6)))]
        # tail
        tx = (x - cx - bx * 0.82) / (w - 1 - cx - bx * 0.82)
        if 0 < tx < 1:
            spread = h * (0.07 + 0.36 * tx ** 1.3)
            if abs(y - cy) < spread and not (tx > 0.62 and abs(y - cy) < (tx - 0.62) * h * 0.62):
                ray = math.sin((y - cy) / spread * 9)
                return "fin" if abs(y - cy) > spread * 0.86 or ray > 0.75 else "fin3" if ray < -0.6 else "fin2"
        # back and belly fins
        for side, a, b, up in ((-1, -0.45, 0.72, 0.42), (1, -0.05, 0.62, 0.30)):
            if kind == 2:
                up *= 1.9
            t = (dx - a) / (b - a)
            if 0 < t < 1 and dy * side > 0:
                top = by * (math.sqrt(max(0.0, 1 - dx * dx)) + up * math.sin(math.pi * t ** (1.7 if kind == 2 else 0.8)) ** 0.7)
                if abs(y - cy) < top:
                    ray = math.sin(t * 24 + dy)
                    return "fin" if abs(y - cy) > top - 1.2 or ray > 0.7 else "fin3" if ray < -0.7 else "fin2"
        return None

    out = []
    for y in range(h):
        for x in range(w):
            p = part(x + 0.5, y + 0.5)
            out.append(tuple(round(v) for v in colors[FISH[p]]) + (255,) if p else (0, 0, 0, 0))
    return w, h, out


ROUND = fish_colors((236, 70, 118), (255, 176, 176), (255, 226, 120), (150, 70, 190))
LONG = fish_colors((44, 104, 236), (120, 190, 255), (255, 218, 60), (255, 206, 48))
TALL = fish_colors((250, 214, 70), (255, 244, 180), (48, 44, 88), (244, 176, 50))


def branch(w, h, seed, color, tip, levels=6, spread=0.5, thick=5.5, shrink=0.80, reach=0.2):
    """A coral that forks."""
    rnd, limbs = random.Random(seed), []

    def grow(x, y, a, size, wide, level):
        x2, y2 = x + size * math.sin(a), y - size * math.cos(a)
        limbs.append((x, y, x2, y2, wide, wide * 0.8, level))
        if level < levels:
            for side in (-1, 1) if level % 3 or level == 0 else (-1, 0.1, 1):
                grow(x2, y2, a * 0.86 + side * spread * (0.6 + 0.8 * rnd.random()), size * shrink * (0.8 + 0.35 * rnd.random()),
                     wide * 0.77, level + 1)
    grow(w / 2, h, 0.05, h * reach, thick, 0)

    def f(x, y):
        best = None
        for x1, y1, x2, y2, w1, w2, level in limbs:
            dx, dy = x2 - x1, y2 - y1
            t = min(1, max(0, ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)))
            ox, oy = x - x1 - t * dx, y - y1 - t * dy
            r = max(1.05, w1 + (w2 - w1) * t)
            d = math.hypot(ox, oy) / r
            if d < 1 and (best is None or level > best[0]):
                best = (level, d, (ox + oy) / r, t)
        if best is None:
            return None
        level, d, side, t = best
        c = mix(color, tip, (level + t - 1.5) / levels)
        return mix(mix(c, (255, 255, 255), 0.34 * max(0, -side)), NIGHT, 0.42 * max(0, side))
    return paint(w, h, f, 0.45)


def fan(w, h, color, tip):
    """A sea fan: a net of fine ribs."""
    n = noise(8)

    def f(x, y):
        dx, dy = (x - w / 2) / (w / 2), (h - y) / h
        r, a = math.hypot(dx * 0.9, dy), math.atan2(dx, dy)
        if y > h - 14 and abs(x - w / 2) < 3.2 - (h - y) * 0.08:
            return color
        if r > 0.93 + 0.06 * math.sin(9 * a) or r < 0.1 or abs(a) > 1.12:
            return None
        rib = abs(math.sin(a * 13 * (1 if r < 0.45 else 2) + 1.5 * n(x / 14, y / 14)))
        ring = abs(math.sin(r * 34 + 2.2 * n(x / 9, y / 9)))
        if rib > 0.36 and ring > 0.42:
            return None
        return mix(mix(color, tip, r * 1.2), NIGHT, 0.3 * rib)
    return paint(w, h, f, 0.25)


def tubes(w, h, seed, color, inside):
    """Sponges: a few open tubes."""
    rnd = random.Random(seed)
    pipes = sorted(((w * (0.15 + 0.7 * i / 5) + rnd.uniform(-3, 3), h * rnd.uniform(0.08, 0.55), rnd.uniform(6, 9.5)) for i in range(6)),
                   key=lambda p: p[1])

    def f(x, y):
        got = None
        for cx, top, r in pipes:
            lean = (h - y) * (cx - w / 2) * 0.004
            dx = (x - cx - lean + (h - y) * 0.02) / r
            e = math.hypot(dx, (y - top - 3) / 3.4)
            if e < 0.68:
                got = mix(inside, NIGHT, 0.5)
            elif e < 1:
                got = mix(color, (255, 255, 255), 0.45)
            elif abs(dx) < 1 - 0.12 * math.sin((y - top) * 0.32) * 0.7 and y > top + 3:
                got = mix(mix(color, (255, 255, 255), max(0, 0.3 - abs(dx + 0.4))), NIGHT, 0.5 * max(0, dx) + 0.12 * (math.sin(y * 0.9) > 0.55))
        return got
    return paint(w, h, f)


def brain(w, h, color, groove):
    """A round coral with winding grooves."""
    n = noise(21)

    def f(x, y):
        dx, dy = (x - w / 2) / (w / 2), (y - h) / h
        r = dx * dx + dy * dy
        if r > 1:
            return None
        z = math.sqrt(1 - r)
        wave = math.sin(26 * n(dx * 2.3 / (0.5 + z) + 5, dy * 2.3 / (0.5 + z) + 5))
        c = mix(color, groove, 0.75 if wave > 0.35 else 0.0)
        light = 0.55 * z - 0.35 * dx - 0.5 * dy
        return mix(mix(c, NIGHT, 0.75 - light), (255, 255, 230), max(0, light - 0.72))
    return paint(w, h, f)


def weed(w, h, seed, color, tip):
    rnd = random.Random(seed)
    blades = [(w * (0.22 + 0.56 * i / 4), rnd.uniform(0, 6), h * rnd.uniform(0.0, 0.4), rnd.uniform(3, 4.6)) for i in range(5)]

    def f(x, y):
        got = None
        for bx, p, top, wide in blades:
            t = (h - y) / (h - top)
            if not 0 <= t <= 1:
                continue
            cx = bx + 7 * t * math.sin(p + (h - y) / 15) + (bx - w / 2) * 0.35 * t
            half = wide * (1 - t) ** 0.5 * (0.8 + 0.35 * math.sin((h - y) / 4.2 + p))
            if abs(x - cx) < half:
                c = mix(color, tip, t)
                got = mix(c, NIGHT, 0.4) if x > cx + half * 0.3 else mix(c, (255, 255, 255), 0.18) if abs(x - cx) < 0.8 else c
        return got
    return paint(w, h, f, 0.35)


def jelly(w, h):
    """Four frames of a jellyfish, one below the other."""
    out = []
    for k in range(4):
        swell = math.sin(k * math.pi / 2)

        def f(x, y, swell=swell, k=k):
            cx, top, r, high = w / 2, 3, w * (0.40 + 0.05 * swell), h * (0.36 - 0.04 * swell)
            dx, dy = (x - cx) / r, (y - top - high) / high
            if dy <= 0 and dx * dx + dy * dy < 1:
                z = math.sqrt(1 - dx * dx - dy * dy)
                c = mix((236, 120, 214), (255, 206, 246), 0.7 * z - 0.6 * dx - 0.5 * dy - 0.3)
                if abs(math.sin(dx * 6.3)) < 0.22 or math.hypot(dx * 1.3, dy + 0.45) < 0.24:
                    c = mix(c, (150, 60, 190), 0.45)
                return c
            if 0 < y - top - high < 4 + 2 * math.sin(dx * 15) and abs(dx) < 1:
                return (178, 72, 196)
            for i in range(7):
                ax = cx + (i - 3) * r * 0.27
                t = (y - top - high) / (h - top - high)
                last = 0.95 - 0.08 * abs(i - 3) - 0.1 * (i % 2)
                if 0 < t < last:
                    sway = ax + 5.5 * t * math.sin(y / 8.5 + i * 1.3 - k * math.pi / 2)
                    if abs(x - sway) < (2.6 if i in (2, 3, 4) else 1.3) * (1.1 - t):
                        return mix((250, 170, 236), (150, 90, 220), t)
            return None
        out += paint(w, h, f, 0.4)[2]
    return w, 4 * h, out


def bubble(size):
    def f(x, y):
        dx, dy = (x - size / 2) / (size / 2), (y - size / 2) / (size / 2)
        r = math.hypot(dx, dy)
        if r > 1:
            return None
        if math.hypot(dx + 0.38, dy + 0.40) < 0.24:
            return 255, 255, 255
        if r > 1 - 2.6 / size:
            return mix((120, 214, 236), (236, 255, 255), 0.5 - 0.6 * (dx + dy))
        if 0.62 < r < 0.8 and dx > 0.25 and dy > 0.25:
            return 190, 240, 248
        return None
    return paint(size, size, f, 0.0, 3)


def star(size, color):
    def f(x, y):
        dx, dy = x - size / 2, y - size / 2
        a = math.atan2(dx, -dy) + 0.2
        p = abs((a * 5 / (2 * math.pi) + 0.5) % 1 - 0.5) * 2    # 0 along an arm, 1 between two
        r = math.hypot(dx, dy) / (size / 2)
        edge = 0.36 + 0.62 * (1 - p) ** 2.3
        if r > edge:
            return None
        if p < 0.16 and int(r * size / 3.4) % 2 and r < 0.8 or r < 0.07:
            return mix(color, (255, 255, 230), 0.7)
        return mix(mix(color, (255, 255, 255), 0.25 - 0.3 * (dx + dy) / size), NIGHT, 0.5 * (r / edge) ** 4)
    return paint(size, size, f)


def chest():
    """An open chest of gold."""
    rnd = random.Random(4)
    coins = [(rnd.uniform(14, 66), rnd.uniform(21, 33), rnd.uniform(4, 5.5)) for _ in range(34)]
    gems = [(26, 21, (240, 60, 90)), (47, 18, (70, 230, 150)), (59, 25, (110, 150, 255))]

    def wood(x, y):
        c = mix((150, 88, 44), (104, 56, 32), (y % 9) / 9)
        return mix(c, NIGHT, 0.45) if y % 9 < 1.2 else mix(c, (210, 140, 80), 0.18 * math.sin(x * 0.8 + 3 * math.sin(y)))

    def f(x, y):
        if 34 <= y < 61 and 6 <= x < 74:        # the front
            if x < 11 or x >= 69 or 24 <= x < 29 or 51 <= x < 56 or y < 38 or y >= 57:
                return mix((236, 186, 72), (150, 96, 34), ((x + y) % 11) / 11)
            if math.hypot(x - 40, y - 45) < 5.5:
                return (40, 28, 30) if math.hypot(x - 40, y - 44.5) < 1.6 or abs(x - 40) < 0.8 and 44 < y < 48.5 else (250, 208, 96)
            return wood(x, y)
        for gx, gy, c in gems:
            d = abs(x - gx) + abs(y - gy)
            if d < 5.5:
                return mix(c, (255, 255, 255), 0.75 if x + y < gx + gy - 2 else 0.1)
        for cx, cy, r in coins:
            d = math.hypot(x - cx, (y - cy) * 1.5)
            if d < r:
                return (255, 246, 170) if d < r * 0.45 else (250, 200, 60) if d < r * 0.8 else (190, 126, 30)
        if 3 <= y < 33 and 8 <= x < 72:         # the lid, seen from inside
            t = (y - 3) / 30
            if abs(x - 40) < 26 + 6 * t:
                rim = abs(x - 40) > 22 + 6 * t or y < 7
                return mix((236, 186, 72), (150, 96, 34), t) if rim else mix(wood(x, y), NIGHT, 0.35 + 0.3 * t)
        return None
    return paint(80, 62, f)


def submarine():
    """172 x 124, and in it a robot; it goes to the right."""
    def inside(x, y, cx, cy, rx, ry, p=2.0):
        return abs((x - cx) / rx) ** p + abs((y - cy) / ry) ** p

    def robot(x, y):
        """The head of the robot of the other scenes, at this size."""
        x, y = x - 102, y - 40
        if math.hypot(x, y + 25) < 3.6:
            return (255, 226, 120) if math.hypot(x + 1, y + 26) < 1.7 else (255, 190, 50)
        if abs(x) < 1.2 and -24 < y < -14:
            return 150, 164, 184
        if inside(x, y, 0, 0, 21, 16, 5) < 1:
            for ex in (-7.5, 9.5):
                d = math.hypot(x - ex, y + 3)
                if d < 6.2:
                    if math.hypot(x - ex - 0.6, y + 5) < 1.4:
                        return 255, 255, 255
                    return (22, 26, 46) if math.hypot(x - ex - 1.8, y + 3) < 3 else (250, 252, 255) if d < 5 else (28, 84, 112)
            if 6 < y < 11 and abs(x - 1) < 12:
                return (220, 232, 242) if int(x + 40) % 4 and 7 < y < 10 else (24, 62, 86)
            return mix(mix((70, 206, 226), (30, 128, 158), (y + 14) / 28), (255, 255, 255), 0.4 * max(0, -(x + y) / 34 - 0.35))
        if inside(x, y, 0, 24, 15, 12, 3) < 1:
            return mix((56, 180, 204), (24, 104, 134), (y - 12) / 18)
        return None

    def f(x, y):
        dome = inside(x, y, 102, 44, 37, 38)
        hull = inside(x, y, 88, 84, 70, 33, 2.4)
        if hull < 1:
            dy, dx = (y - 84) / 33, (x - 88) / 70
            for px in (46, 80, 114):            # portholes
                d = math.hypot(x - px, y - 86)
                if d < 11.5:
                    if d > 8:
                        return mix((255, 226, 130), (166, 104, 40), 0.5 + (x - px + y - 86) / 22)
                    return (226, 252, 255) if -6 < x - px + (y - 86) < -2.5 else mix((60, 170, 206), (22, 74, 128), (y - 78) / 16)
            if abs(math.hypot(x - 143, y - 84) - 6) < 2.4:
                return 255, 216, 100
            if math.hypot(x - 143, y - 84) < 4:
                return 255, 250, 214
            c = (236, 72, 58)
            if dy > 0.42:
                c = (246, 236, 214)
            elif dy > 0.34:
                c = (255, 200, 70)
            light = 0.62 - 0.5 * dy - 0.12 * dx
            c = mix(c, NIGHT, 0.62 - light) if light < 0.62 else mix(c, (255, 226, 200), (light - 0.62) * 0.75)
            if abs(dx) < 0.93 and abs((x + 4) % 34 - 17) < 0.7:
                c = mix(c, NIGHT, 0.35)         # plates, and their rivets
            if abs(dy + 0.62) < 0.06 and abs((x + 4) % 8.5 - 4) < 1.0:
                c = mix(c, (255, 240, 220), 0.6)
            return c
        if 58 < y < 66 and abs(x - 102) < 41:   # the ring the dome stands on
            return mix((255, 226, 130), (166, 104, 40), (y - 58) / 8)
        if dome < 1 and y < 62:
            if dome > 0.9:
                return mix((236, 255, 255), (96, 186, 214), 0.5 + (x - 102 + y - 44) / 70)
            if 0.62 < dome < 0.76 and x < 92 and y < 36:
                return 240, 255, 255
            r = robot(x, y)
            if r:
                return r
            return mix((150, 226, 240), (58, 142, 186), (y - 8) / 56)
        if 14 < x < 40 and 40 < y < 64 and (x - 14) * 0.9 > 64 - y - 4 and x < 36:      # fin on top
            return mix((255, 200, 70), (196, 120, 40), (y - 40) / 24)
        if 6 < x < 22 and abs(y - 84) < 5:
            return mix((214, 222, 232), (96, 110, 134), (y - 79) / 10)
        for side in (-1, 1):                    # the propeller
            if inside(x, y, 8, 84 + side * 15, 5.5, 13) < 1:
                return mix((255, 214, 96), (176, 108, 38), abs(y - 84 - side * 15) / 13)
        if 56 < x < 61 and 10 < y < 62 or 56 < x < 72 and 10 < y < 16:                  # periscope
            return mix((220, 228, 238), (110, 124, 148), (x - 56) / 6 if y > 16 else (y - 10) / 6)
        if 72 <= x < 75 and 8 < y < 18:
            return 120, 220, 255
        return None
    return paint(172, 124, f, 0.62, 3)


LETTERS = {"I": "111 010 010 010 010 010 111", "T": "11111 00100 00100 00100 00100 00100 00100", "'": "1 1 0 0 0 0 0",
           "S": "01111 10000 10000 01110 00001 00001 11110", "A": "01110 10001 10001 11111 10001 10001 10001",
           "L": "10000 10000 10000 10000 10000 10000 11111", "D": "11110 10001 10001 10001 10001 10001 11110",
           "G": "01111 10000 10000 10011 10001 10001 01111", "O": "01110 10001 10001 10001 10001 10001 01110",
           "M": "10001 11011 10101 10101 10001 10001 10001", "E": "11111 10000 10000 11110 10000 10000 11111",
           "R": "11110 10001 10001 11110 10100 10010 10001", "P": "11110 10001 10001 11110 10000 10000 10000", "H": "10001 10001 10001 11111 10001 10001 10001", " ": "0 0 0 0 0 0 0"}


def sign(words, size=5):
    """Letters of size x size blocks, with light from above and a dark rim."""
    columns = [""] * 7
    for ch in words:
        for i, row in enumerate(LETTERS[ch].split()):
            columns[i] += row + ("00" if ch == " " else "0")
    n = len(columns[0])
    lit = lambda i, j: 0 <= i < 7 and 0 <= j < n and columns[i][j] == "1"
    w, h = n * size + 6, 7 * size + 8
    out = []
    for y in range(h):
        for x in range(w):
            i, j = (y - 3) // size, (x - 3) // size
            if lit(i, j):
                p, q = (x - 3) % size, (y - 3) % size
                c = mix((255, 250, 206), (255, 146, 60), (y - 3) / (7 * size))
                if q == 0 and not lit(i - 1, j) or p == 0 and not lit(i, j - 1):
                    c = (255, 255, 246)
                elif q == size - 1 and not lit(i + 1, j) or p == size - 1 and not lit(i, j + 1):
                    c = mix(c, (150, 40, 60), 0.6)
                out.append(tuple(round(v) for v in c) + (255,))
            elif any(lit((y - 3 + b) // size, (x - 3 + a) // size) for a in (-2, 0, 2) for b in (-3, -2, 0, 2)):
                out.append((22, 30, 70, 255))
            else:
                out.append((0, 0, 0, 0))
    return w, h, out


def ripples(size=128):
    """Light in moving water, seen from below. It repeats both ways."""
    k = 2 * math.pi / size
    out = []
    for y in range(size):
        for x in range(size):
            p = x + 9 * math.sin(k * y + 1) + 6 * math.sin(2 * k * (x + y)) + 3 * math.sin(5 * k * y)
            q = y + 9 * math.sin(k * x + 4) + 6 * math.sin(2 * k * (y - x) + 2) + 3 * math.sin(4 * k * x)
            net = min(abs(math.sin(1.5 * k * (p + q))), abs(math.sin(k * (p - 2 * q))), abs(math.sin(k * (2 * p + q) + 1)))
            glow = max(0.0, 1 - net * 3.4) ** 1.6
            deep = 0.5 + 0.25 * math.sin(k * p) + 0.25 * math.sin(k * q + 2)
            c = mix(mix((30, 116, 176), (44, 146, 198), deep), (178, 238, 236), round(glow * 12) / 12 * 0.62)
            out.append(tuple(round(v / 4) * 4 for v in c) + (255,))
    return size, size, out


def sand(w=64, h=64):
    """The floor, 64 dots high; it repeats sideways, and its top edge is uneven."""
    rnd, out, k = random.Random(9), [], 2 * math.pi / w
    grain = [[rnd.random() for _ in range(w)] for _ in range(h)]
    for y in range(h):
        for x in range(w):
            top = 7 + 3 * math.sin(k * x + 1) + 2 * math.sin(3 * k * x)
            if y < top:
                out.append((0, 0, 0, 0))
                continue
            wave = math.sin((y - top) * 0.55 + 1.6 * math.sin(k * x) + 0.8 * math.sin(2 * k * x + y / 9))
            c = mix((250, 226, 168), (196, 156, 108), 0.45 + 0.35 * wave + (y - top) / 160)
            c = mix(c, (255, 250, 226), 0.8) if grain[y][x] > 0.985 else mix(c, (120, 88, 74), 0.5) if grain[y][x] < 0.02 else c
            out.append(tuple(round(v) for v in (mix(c, NIGHT, 0.4) if y < top + 1.2 else c)) + (255,))
    return w, h, out


PICTURES = {
    "sea": sea, "sub": submarine, "chest": chest,
    "fish_round": lambda: fish(56, 36, 0, ROUND), "fish_long": lambda: fish(40, 20, 1, LONG),
    "fish_tall": lambda: fish(60, 58, 2, TALL), "fish_small": lambda: fish(24, 13, 1, LONG),
    "coral_red": lambda: branch(120, 118, 5, (214, 44, 78), (255, 150, 140)),
    "coral_gold": lambda: branch(92, 84, 12, (226, 128, 32), (255, 226, 120), 5, 0.62, 5.0),
    "fan": lambda: fan(104, 96, (120, 44, 160), (226, 120, 230)),
    "tubes": lambda: tubes(76, 74, 3, (246, 170, 60), (150, 60, 30)),
    "brain": lambda: brain(88, 50, (110, 206, 150), (36, 110, 104)),
    "weed": lambda: weed(52, 104, 6, (24, 104, 74), (142, 220, 92)),
    "jelly": lambda: jelly(56, 76),
    "bubble": lambda: bubble(20), "bubble_small": lambda: bubble(10),
    "star": lambda: star(34, (255, 112, 76)),
    "ripples": ripples, "sand": sand,
    **{f"letter_{c}": lambda c=c: sign(c, 6) for c in "LOPTHESARM"},
    "sign1": lambda: sign("IT'S ALL DIGITAL"), "sign2": lambda: sign("TO ME"),
}
