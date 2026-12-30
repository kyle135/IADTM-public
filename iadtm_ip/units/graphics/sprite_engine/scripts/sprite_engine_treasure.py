# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""The art of the scene 15_treasure, for sprite_engine_art.py: a chest that is shut, a shell with its
pearl, and the lamps of a panel. The rest of what the scene shows is the other scenes'."""
import math

from sprite_engine_deep import dots
from sprite_engine_reef import LETTERS, NIGHT, mix, paint, sign

LETTERS.update({"U": "10001 10001 10001 10001 10001 10001 01110", "C": "01110 10001 10000 10000 10000 10001 01110",
                "N": "10001 11001 10101 10101 10011 10001 10001"})


def shut():
    """The chest of the reef, closed: the same front, and its lid seen from outside."""
    def wood(x, y):
        c = mix((150, 88, 44), (104, 56, 32), (y % 9) / 9)
        return mix(c, NIGHT, 0.45) if y % 9 < 1.2 else mix(c, (210, 140, 80), 0.18 * math.sin(x * 0.8 + 3 * math.sin(y)))

    def gold(x, y):
        return mix((236, 186, 72), (150, 96, 34), ((x + y) % 11) / 11)

    def f(x, y):
        if 36 <= y < 61 and 6 <= x < 74:        # the front
            if x < 11 or x >= 69 or 24 <= x < 29 or 51 <= x < 56 or y >= 57:
                return gold(x, y)
            return wood(x, y)
        if 14 <= y < 36 and 5 <= x < 75:        # the lid, round towards the back
            t = (y - 14) / 22
            if abs(x - 40) > 35 - 5 * (1 - t) ** 3:
                return None
            c = gold(x, y) if y >= 32 or y < 16.5 or x < 11 or x >= 69 or 24 <= x < 29 or 51 <= x < 56 else wood(x, y + 3)
            return mix(mix(c, (255, 240, 200), 0.35 * max(0.0, 1 - abs(t - 0.3) * 4)), NIGHT, 0.25 * t)
        return None

    def with_lock(x, y):
        if math.hypot(x - 40, y - 38) < 6.5:
            return (40, 28, 30) if math.hypot(x - 40, y - 37) < 1.7 or abs(x - 40) < 0.9 and 37 < y < 42 else (250, 208, 96)
        return f(x, y)
    return paint(80, 62, with_lock)


def shell(w=92, h=64):
    """An open clam: the upper half stands up, the lower one lies in front."""
    cx = w / 2

    def half(x, y, foot, wide, high, inside):
        """A fan of ribs that grows from (cx, foot); high < 0 grows down."""
        u, v = (x - cx) / wide, (foot - y) / high
        r, t = math.hypot(u, v), math.atan2(u, v)
        if v < -0.02 or r > 0.93 + 0.055 * math.cos(11 * t):
            return None
        rib = 0.5 + 0.5 * math.cos(11 * t)
        c = mix((250, 214, 226), (206, 130, 176), rib * 0.55) if inside else mix((236, 150, 170), (150, 76, 140), rib * 0.8)
        c = mix(c, (120, 60, 120), 0.5 * max(0.0, 0.45 - r)) if inside else mix(c, (255, 232, 220), 0.5 * max(0.0, r - 0.72) * 3)
        return c

    def f(x, y):
        lower = half(x, y, h * 0.62, w * 0.49, -h * 0.40, False)
        if lower:
            return lower
        if abs(y - h * 0.62) < 2.4 and abs(x - cx) < w * 0.45:      # its lip
            return 255, 226, 226
        return half(x, y, h * 0.66, w * 0.46, h * 0.68, True)
    return paint(w, h, f)


def pearl(size=30):
    def f(x, y):
        dx, dy = (x - size / 2) / (size / 2 - 0.6), (y - size / 2) / (size / 2 - 0.6)
        r2 = dx * dx + dy * dy
        if r2 > 1:
            return None
        light = max(0.0, -0.45 * dx - 0.6 * dy + 0.66 * math.sqrt(1 - r2))
        sheen = 0.5 + 0.5 * math.sin(5 * dx + 3 * dy)
        c = mix((150, 130, 176), mix((240, 236, 255), (255, 228, 236), sheen), 0.2 + 0.8 * light)
        c = mix(c, (150, 220, 240), 0.35 * max(0.0, r2 - 0.55) * 2)     # light from below
        return tuple(mix(c, (255, 255, 255), min(1.0, light ** 18 * 1.3))) + (1.0,)
    return dots(size, size, f, 4)


def lamp(size=22):
    """A round lamp in a dark ring, grey: TINT lights it."""
    def f(x, y):
        dx, dy = x - size / 2, y - size / 2
        r = math.hypot(dx, dy)
        if r > size / 2 - 0.4:
            return None
        if r > size / 2 - 2.6:
            return tuple(mix((70, 76, 92), (18, 22, 34), 0.5 + (dx + dy) / size)) + (1.0,)
        v = 200 - 6.5 * r + 60 * max(0.0, 1 - math.hypot(dx + 3, dy + 3.4) / 3.4)
        return v, v, v, 1.0
    return dots(size, size, f, 4)


PICTURES = {"shut": shut, "shell": shell, "pearl": pearl, "lamp": lamp,
            "sign_touch": lambda: sign("TOUCH AND GOLD")}
