#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The sprites of Greek's first game, a top-down shooter after the end of the world.

    charon_art.py <out directory>

Everything is drawn here, nothing is copied. Sprites look up the screen, so the engine can turn them
any way. Each has at most 15 colours and a clear one: a 4-bit texture with a palette bank of its own. Only
the rig has more, for an 8-bit one.
Shapes are lit solids, and their light is cut to the few steps of a material's colours, which gives
the look of 16-bit pixel art. Writes one PNG a sprite, sheet.png and scene.png.
"""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw

RAMPS = {k: [tuple(int(c[i:i+2], 16) for i in (0, 2, 4)) for c in v.split()] for k, v in {
    "skin":   "4f2c1f 7f4d33 ab754a cb9c6c",
    "leather":"271915 432b20 65422b 85603c",
    "olive":  "20281a 38432a 586539 818d52",
    "coat":   "3b3027 5f4e39 86714f ab9570",
    "steel":  "1f2126 3b4047 5d646a 82878a a5a8a5",
    "rust":   "32170f 5c2a18 87421f ad6230",
    "red":    "420f14 771d1d a63428 c75a3c",
    "toxic":  "12361d 23702a 55b02f a8e64a eaffa0",
    "flesh":  "232f27 3c523c 627a4e 8b9d66",
    "bone":   "5a4d40 8d7d66 b9aa8b d8ccae",
    "black":  "0e0d11 1d1c22 302f37 484850",
    "slime":  "1b2a18 2c4a20 44702a 6f9a38 a9cf5a",
    "fire":   "7c1c12 d8481a fb9b2b ffe27c fffce4",
    "hazard": "4f3a12 8c691c c29a2e dcbf5c",
    "blue":   "18222f 2c4154 47657a 6d8c9a",
    "dirt":   "4a3a30 5d4a3a 6f5a45 806a51",
    "road":   "2b2a2f 38373c 454449 545257"}.items()}
OUTLINE = (13, 10, 14)
GLOW = ("fire", "toxic")
LIGHT = np.array([-0.45, -0.6, 0.66]); LIGHT /= np.linalg.norm(LIGHT)


class Art:
    def __init__(self, w, h, zoom=1.0):
        """w x h units of zoom dots each."""
        self.zoom = zoom; w, h = round(w * zoom), round(h * zoom); self.w, self.h = w, h
        self.rgb = np.zeros((h, w, 3), np.uint8)
        self.on = np.zeros((h, w), bool)
        rng = np.random.default_rng(w * 1000 + h); g = rng.random((h // 4 + 2, w // 4 + 2)).repeat(4, 0).repeat(4, 1)[:h, :w]
        self.dirt = (g - .5) * .10 + (rng.random((h, w)) - .5) * .13
        y, x = np.mgrid[0:h, 0:w]
        self.x, self.y = (x + 0.5) / zoom, (y + 0.5) / zoom
        self.under = {tuple(c): tuple(r[max(i - 1, 0)]) for r in RAMPS.values() for i, c in enumerate(r)}

    def _put(self, m, nx, ny, mat, lift=0.0, shade=True):
        """Colours the dots m with a material, lit by the slope there, and darkens what is beside it."""
        if shade:
            ring = np.zeros_like(m)
            for dx, dy in ((1, 0), (1, 1), (0, 1)):
                ring[dy:, dx:] |= m[:self.h - dy, :self.w - dx]
            for j, i in zip(*np.nonzero(ring & ~m & self.on)):
                self.rgb[j, i] = self.under.get(tuple(self.rgb[j, i]), tuple(self.rgb[j, i]))
        ramp = np.array(RAMPS[mat], np.uint8)
        nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0, 1))
        lit = nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2]
        lit = (lit + 0.25) / 1.25
        if mat not in GLOW:                     # Matt and dirty: little light on top, and worn unevenly
            lit = 0.12 + 0.68 * lit + self.dirt
        lit = np.clip(lit + lift, 0, 0.999)
        self.rgb[m] = ramp[(lit * len(ramp)).astype(int)][m]
        self.on |= m

    def _local(self, cx, cy, turn):
        c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
        dx, dy = self.x - cx, self.y - cy
        return dx * c + dy * s, -dx * s + dy * c, c, s

    def ball(self, cx, cy, rx, ry, mat, turn=0, lift=0.0, flat=1.0):
        u, v, c, s = self._local(cx, cy, turn)
        u, v = u / rx, v / ry
        m = u * u + v * v <= 1
        u, v = u * flat, v * flat
        self._put(m, np.clip(u * c - v * s, -1, 1), np.clip(u * s + v * c, -1, 1), mat, lift)

    def box(self, cx, cy, w, h, mat, turn=0, lift=0.0, bevel=1.3, round_=0.0):
        u, v, c, s = self._local(cx, cy, turn)
        hw, hh = w / 2, h / 2
        m = (abs(u) <= hw) & (abs(v) <= hh)
        if round_:
            qx, qy = np.maximum(abs(u) - hw + round_, 0), np.maximum(abs(v) - hh + round_, 0)
            m &= qx * qx + qy * qy <= round_ * round_
        eu = np.where(hw - abs(u) < bevel, np.sign(u) * 0.75, 0)
        ev = np.where(hh - abs(v) < bevel, np.sign(v) * 0.75, 0)
        both = (eu != 0) & (ev != 0)
        eu, ev = np.where(both, eu * .7, eu), np.where(both, ev * .7, ev)
        self._put(m, eu * c - ev * s, eu * s + ev * c, mat, lift)

    def rod(self, x0, y0, x1, y1, r, mat, lift=0.0, r1=None):
        r1 = r if r1 is None else r1
        dx, dy = x1 - x0, y1 - y0
        t = np.clip(((self.x - x0) * dx + (self.y - y0) * dy) / (dx * dx + dy * dy + 1e-9), 0, 1)
        px, py, rr = self.x - x0 - t * dx, self.y - y0 - t * dy, r + (r1 - r) * t
        m = px * px + py * py <= rr * rr
        self._put(m, np.clip(px / rr, -1, 1) * .95, np.clip(py / rr, -1, 1) * .95, mat, lift)

    def poly(self, pts, mat, level):
        im = Image.new("1", (self.w, self.h)); ImageDraw.Draw(im).polygon([(x * self.zoom - .5, y * self.zoom - .5) for x, y in pts], fill=1)
        m = np.array(im); self.rgb[m] = RAMPS[mat][level]; self.on |= m

    def dots(self, pts, mat, level):
        z = self.zoom
        for x, y in pts:
            y0, y1, x0, x1 = (int(int(v) * z + .5) for v in (y, y + 1, x, x + 1))
            if x0 >= 0 and y0 >= 0:
                self.rgb[y0:y1, x0:x1] = RAMPS[mat][level]; self.on[y0:y1, x0:x1] = True

    def line(self, x0, y0, x1, y1, mat, level, only=False):
        n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
        p = [(round(x0 + (x1 - x0) * i / max(n - 1, 1)), round(y0 + (y1 - y0) * i / max(n - 1, 1))) for i in range(n)]
        self.dots([q for q in p if not only or (0 <= q[0] * self.zoom < self.w and 0 <= q[1] * self.zoom < self.h and self.on[int(q[1] * self.zoom), int(q[0] * self.zoom)])], mat, level)

    def speckle(self, mat, level, share, seed):
        m = (np.random.default_rng(seed).random((self.h, self.w)) < share) & self.on
        self.rgb[m] = RAMPS[mat][level]

    def done(self, outline=True, most=15):
        if outline:
            m = self.on; e = np.zeros_like(m)
            e[1:] |= m[:-1]; e[:-1] |= m[1:]; e[:, 1:] |= m[:, :-1]; e[:, :-1] |= m[:, 1:]
            e &= ~m; self.rgb[e] = OUTLINE; self.on = m | e
        # Too many colours: the one that is missed least goes to its nearest
        while True:
            col, n = np.unique(self.rgb[self.on], axis=0, return_counts=True)
            if len(col) <= most: break
            c = col.astype(float); g = c.mean(1, keepdims=True); c = np.hstack([g * 1.7, (c - g) * 3]); d = ((c[:, None] - c[None]) ** 2).sum(2); d[np.arange(len(c)), np.arange(len(c))] = 1 << 30
            k = (np.minimum(n, 60) * d.min(1)).argmin()
            self.rgb[(self.rgb == col[k]).all(2) & self.on] = col[d[k].argmin()]
        return Image.fromarray(np.dstack([self.rgb * self.on[..., None], self.on * np.uint8(255)]).astype(np.uint8), "RGBA")


# ---- People. Legs and body are sprites of their own: he runs one way and aims another ---------------
def legs(step, cloth):
    a = Art(32, 32, 1.5); s = [0, 5, 0, -5][step]
    for x, d in ((12.5, s), (19.5, -s)):
        a.rod(x, 17, x, 17 - d * .8, 2.6, cloth)
        a.ball(x, 15.5 - d, 2.3, 3.6, "black", lift=.1)
    return a.done()

def survivor(fire=False):
    a = Art(32, 32, 1.5); k = 1 if fire else 0
    a.poly([(9, 18), (23, 18), (25, 27), (20, 25), (16, 28), (12, 25), (7, 27)], "coat", 1)     # Coat tails
    a.line(16, 20, 16, 26, "coat", 0); a.line(11, 20, 9, 25, "coat", 0); a.line(21, 20, 23, 25, "coat", 0)
    a.ball(16, 17.5, 8.6, 4.8, "coat")
    a.box(16, 22, 9, 6, "olive", round_=1.5); a.line(13, 22, 19, 22, "olive", 0); a.box(16, 25.6, 10, 2.6, "leather")
    a.box(19.6, 6 + k, 2.6, 12, "black", lift=.12); a.box(19.6, 11 + k, 3.6, 5, "leather")      # Rifle
    a.box(19.6, 7.5 + k, 1.6, 5, "steel", lift=.1)
    a.rod(8.6, 17, 10.5, 11.5, 2.5, "coat"); a.rod(10.5, 11.5, 17.5, 8.5 + k, 2.0, "coat"); a.ball(18, 8.4 + k, 1.7, 1.7, "leather", lift=.2)
    a.rod(23.6, 17, 22.6, 13 + k, 2.5, "coat"); a.ball(21, 12.6 + k, 1.8, 1.8, "leather", lift=.2)
    a.ball(8.4, 17.4, 3.2, 3.0, "steel", lift=-.08)                                            # One steel shoulder
    a.ball(16, 18.4, 5.2, 3.4, "red")                                                          # Scarf
    a.rod(19, 20.5, 21.5, 25, 1.3, "red")
    a.ball(16, 16, 4.4, 4.7, "leather")                                                        # Hat of leather, goggles
    a.line(12, 13, 19, 13, "black", 0); a.dots([(13, 12), (14, 12), (17, 12), (18, 12)], "toxic", 3); a.dots([(13, 12), (17, 12)], "toxic", 4)
    return a.done()

def raider(fire=False):
    a = Art(32, 32, 1.5); k = 1 if fire else 0
    a.ball(16, 17.5, 9, 5, "skin")
    a.line(10, 20, 21, 14, "black", 1); a.line(10, 14, 21, 20, "black", 1); a.box(16, 21.8, 11, 2.5, "black", lift=.1)
    a.box(20, 7.5 + k, 3.6, 11, "steel", lift=-.1); a.line(20, 2 + k, 20, 9 + k, "black", 0); a.box(20, 13 + k, 3, 5, "leather")
    a.rod(8, 17, 11, 11, 2.4, "skin"); a.rod(11, 11, 18, 9 + k, 1.9, "skin"); a.rod(24, 17, 22, 13 + k, 2.4, "skin")
    a.ball(11, 11, 2.2, 2.2, "black", lift=.15); a.ball(18.2, 9 + k, 1.6, 1.6, "skin"); a.ball(21.6, 13 + k, 1.6, 1.6, "skin")
    for x, d in ((7.4, -1), (24.6, 1)):                                                        # Spiked tyre pads
        for t in (-55, 0, 55):
            r = math.radians(t); a.rod(x + d * 2.4 * math.cos(r), 17.4 + 2.4 * math.sin(r), x + d * 5.6 * math.cos(r), 17.4 + 5.6 * math.sin(r), 1.1, "bone", r1=.5)
        a.ball(x, 17.4, 3.7, 3.7, "black", lift=.08); a.dots([(x - 1, 16)], "black", 3)
    a.ball(16, 16.4, 4.2, 4.5, "skin")
    a.line(12, 14, 19, 14, "black", 0)
    a.box(16, 16.2, 2.4, 11, "red", lift=.12); a.dots([(15, 11), (16, 10), (15, 13), (15, 15)], "red", 3)
    return a.done()

def mutant(step):
    a = Art(48, 48, 4 / 3); s = [0, 2.5, 0, -2.5][step]
    a.ball(18, 29 - s, 4.2, 6, "leather"); a.ball(30, 29 + s, 4.2, 6, "leather")
    a.rod(11, 25, 6.5, 16.5 + s, 4.4, "flesh"); a.rod(6.5, 16.5 + s, 11, 10 + s, 3.7, "flesh")      # Long arms, claws
    a.rod(37, 25, 41, 17 - s, 3.4, "flesh"); a.rod(41, 17 - s, 37, 10 - s, 2.7, "flesh")
    for x, y in ((9, 9 + s), (12, 8 + s), (14.5, 10 + s)): a.rod(x, y, x + 1.2, y - 4.5, 1.3, "bone", r1=.5)
    for x, y in ((34, 9 - s), (36.5, 8 - s), (39, 9 - s)): a.rod(x, y, x - .8, y - 4, 1.0, "bone", r1=.4)
    a.ball(24, 27, 15, 9.5, "flesh")
    a.ball(13, 24.5, 8, 7.5, "flesh", lift=.05); a.ball(35, 25.5, 5.6, 5.4, "flesh")
    a.ball(24, 31, 8, 5, "flesh", lift=-.1)
    for i in range(5): a.ball(24, 24.5 + 2.9 * i, 1.7, 1.1, "bone")                             # Spine
    for x, y, r in ((11, 22, 2.5), (15.5, 27.5, 1.9), (32, 30, 2.2), (36.5, 24, 1.5), (18.5, 32, 1.5)):
        a.ball(x, y, r + .9, r + .9, "flesh", lift=-.35); a.ball(x, y, r, r, "toxic", lift=.18)
    a.box(33, 21.5, 3, 9, "leather", turn=60)
    a.ball(24, 19.5, 5, 5.4, "flesh", lift=.08); a.ball(24, 15.6, 3.6, 2.4, "flesh", lift=-.12)
    a.dots([(21, 16), (26, 16), (22, 16), (25, 16)], "red", 2); a.dots([(21, 16), (26, 16)], "fire", 3)
    a.dots([(22, 14), (24, 13), (25, 14)], "bone", 3)
    return a.done()

def hound(step):
    a = Art(32, 48, 1.25); s = [4, 0, -4, 0][step]
    for x, y, d in ((10.5, 18, s), (21.5, 18, -s), (11, 32, -s), (21, 32, s)):
        a.rod(16 + (x - 16) * .6, y, x, y - 1 - d, 2.1, "leather"); a.ball(x, y - 3 - d, 1.8, 2.5, "leather", lift=.08)
        a.dots([(x - 1, y - 6 - d), (x, y - 6 - d)], "bone", 3)
    a.rod(16, 36, 16 + s * .7, 45, 1.5, "leather", r1=.7)
    a.ball(16, 31, 5, 7.5, "leather"); a.ball(16, 20, 6, 8, "leather", lift=.03)
    a.ball(13.5, 29, 2.2, 3, "red", lift=-.12); a.dots([(12, 28), (13, 29), (13, 31)], "bone", 2)   # Bare ribs
    for i in range(6): a.dots([(15, 17 + 3 * i), (16, 17 + 3 * i)], "bone", 1 + (i % 2))
    a.box(16, 14, 8.5, 2.6, "steel", lift=-.05)
    for x in (12, 16, 20): a.dots([(x, 12)], "bone", 3)
    a.ball(16, 9.5, 4, 4.6, "leather", lift=.05); a.ball(16, 4.8, 2.3, 3.4, "leather", lift=-.08)
    a.rod(12.4, 11, 10.5, 14, 1.3, "leather", lift=-.15); a.rod(19.6, 11, 21.5, 14, 1.3, "leather", lift=-.15)
    a.dots([(13, 8), (18, 8)], "fire", 3); a.dots([(14, 8), (17, 8)], "red", 2); a.dots([(14, 2), (17, 2)], "bone", 3); a.dots([(15, 1), (16, 1)], "black", 0)
    return a.done()

# ---- Machines -------------------------------------------------------------------------------------
def tyre(a, x, y, w=8, h=14):
    a.box(x, y, w, h, "black", round_=2, bevel=1.6, lift=.05)
    for i in range(int(h / 2.5)): a.line(x - w / 2 + 1, y - h / 2 + 1.5 + 2.5 * i, x + w / 2 - 2, y - h / 2 + 1.5 + 2.5 * i, "black", 0)

def buggy():
    a = Art(56, 80)
    for x, y, w, h in ((9, 20, 9, 16), (47, 20, 9, 16), (9, 59, 12, 20), (47, 59, 12, 20)): tyre(a, x, y, w, h)
    for y in (20, 59): a.rod(14, y, 42, y, 1.6, "steel", lift=-.1)
    a.box(28, 58, 24, 26, "rust", round_=3); a.box(28, 26, 17, 34, "rust", round_=4)
    a.poly([(21, 14), (35, 14), (33, 26), (23, 26)], "rust", 3); a.line(28, 14, 28, 26, "bone", 2); a.line(27, 14, 27, 26, "bone", 1)
    a.speckle("rust", 1, .05, 3); a.speckle("leather", 1, .03, 4)
    a.box(28, 10, 32, 3.4, "steel")                                                            # Ram with teeth
    for x in range(14, 44, 5): a.poly([(x - 2, 9), (x + 2.6, 9), (x + .4, 2)], "steel", 3); a.line(x + 1, 4, x + 2, 8, "steel", 1)
    for x in (18, 38): a.ball(x, 15, 2.6, 2.2, "hazard", lift=.2)
    a.box(28, 41, 17, 17, "black", round_=3); a.box(28, 45, 9, 7, "leather", round_=2)          # Seat
    a.ball(28, 41, 6, 3.6, "coat"); a.ball(28, 41, 3.6, 3.8, "red"); a.line(26, 38, 29, 38, "toxic", 3)
    a.rod(20, 33, 20, 51, 1.3, "steel"); a.rod(36, 33, 36, 51, 1.3, "steel"); a.rod(20, 33, 36, 33, 1.3, "steel"); a.rod(20, 51, 36, 51, 1.3, "steel")
    a.box(28, 61, 15, 14, "steel", lift=-.12)                                                  # Engine, pipes
    for y in (56, 59.5, 63, 66.5): a.box(23.6, y, 4.6, 2.2, "steel", bevel=.7); a.box(32.4, y, 4.6, 2.2, "steel", bevel=.7)
    a.ball(28, 61, 2.4, 5, "black", lift=.12)
    for x in (18, 38): a.rod(x, 56, x, 75, 1.8, "steel", lift=-.05); a.ball(x, 75.5, 1.4, 1.2, "fire", lift=-.1)
    a.box(28, 71.6, 12, 4, "hazard")
    for x in (23, 27, 31): a.line(x, 73, x + 2, 70, "black", 0)
    return a.done()

def turret():
    a = Art(32, 48)
    for x in (12.5, 19.5): a.box(x, 13, 3.4, 24, "steel", lift=-.08); a.box(x, 3.5, 4.6, 4, "black", lift=.15); a.box(x, 14, 4.8, 3, "black", lift=.1)
    a.ball(16, 31, 11, 11, "olive", flat=.75); a.ball(16, 31, 7.6, 7.6, "olive", lift=.05, flat=.6)
    for t in range(0, 360, 45): a.dots([(16 + 9.3 * math.cos(math.radians(t)), 31 + 9.3 * math.sin(math.radians(t)))], "steel", 3)
    a.box(16, 33, 6, 6, "black", round_=2); a.box(16, 24, 9, 3, "steel"); a.dots([(15, 24), (16, 24)], "red", 2)
    return a.done()

def rig():
    a = Art(96, 192)
    for x in (13, 83):
        for y in (40, 104, 124, 158, 177): tyre(a, x, y, 13, 18)
    a.box(48, 45, 58, 52, "rust", round_=5); a.box(48, 24, 46, 26, "rust", round_=6)
    a.box(48, 128, 62, 118, "black", round_=4, lift=.05)                                       # Trailer, its tank
    a.box(48, 130, 50, 106, "steel", round_=14, bevel=6, lift=-.12); a.ball(48, 130, 17, 50, "steel", flat=.6, lift=-.05)
    for y in (92, 118, 142, 168): a.box(48, y, 51, 4.5, "rust")
    a.box(48, 105, 34, 12, "hazard")
    for x in range(32, 66, 7): a.poly([(x, 111), (x + 4, 111), (x + 8, 99), (x + 4, 99)], "black", 0)
    a.ball(48, 155, 7.5, 7.5, "bone"); a.box(48, 161, 7, 5, "bone")                             # A skull on it
    a.dots([(44, 154), (45, 154), (44, 155), (45, 155), (50, 154), (51, 154), (50, 155), (51, 155), (47, 158), (48, 158), (46, 162), (48, 162), (50, 162)], "black", 0)
    a.speckle("rust", 1, .035, 7); a.speckle("leather", 0, .015, 8)
    a.poly([(23, 47), (73, 47), (69, 38), (27, 38)], "blue", 1); a.poly([(30, 46), (40, 46), (44, 39), (36, 39)], "blue", 2); a.line(48, 38, 48, 47, "black", 0)
    a.box(48, 58, 48, 18, "rust", lift=.08); a.box(48, 58, 16, 10, "black", round_=2)
    a.box(48, 24, 22, 20, "steel", lift=-.1)                                                   # Its motor
    for y in range(17, 33, 4): a.box(41.5, y, 8, 2.6, "steel", bevel=.8); a.box(54.5, y, 8, 2.6, "steel", bevel=.8)
    a.ball(48, 24, 3.6, 8, "red")
    for x in (22, 74): a.rod(x, 58, x, 82, 3.2, "steel"); a.ball(x, 58, 2.6, 2.6, "black"); a.ball(x, 58, 1.4, 1.4, "fire")
    a.poly([(3, 20), (48, 9), (93, 20), (93, 14), (48, 3), (3, 14)], "steel", 1); a.line(3, 14, 48, 4, "steel", 3); a.line(48, 4, 92, 14, "steel", 2)
    for i in range(9):                                                                         # Plough with spikes
        x = 6 + 10.5 * i; y = 13 - 10 * (1 - abs(x - 48) / 45); a.rod(x, y + 5.5, x, y - 1.5, 2.2, "bone", r1=.6)
    for x in (28, 68): a.ball(x, 21, 3.4, 2.8, "hazard", lift=.2)
    for x, y in ((22, 88), (74, 88), (22, 185), (74, 185)): a.ball(x, y, 3.4, 3.4, "bone", lift=-.05); a.dots([(x - 2, y), (x + 1, y)], "black", 0)
    return a.done(most=255)

# ---- What lies about -------------------------------------------------------------------------------
def barrel(kind):
    a = Art(24, 24); m = {"fuel": "red", "toxic": "hazard", "rust": "rust"}[kind]
    a.ball(12, 12, 10, 10, m, flat=.97); a.ball(12, 12, 8.4, 8.4, m, lift=-.42, flat=.1); a.ball(12, 12.4, 7.4, 7.6, m, lift=-.12, flat=.05)
    a.ball(8.4, 7.6, 1.5, 1.5, "steel"); a.ball(16, 17, 1.1, 1.1, "steel")
    if kind == "toxic":
        for t in (90, 210, 330):
            r = math.radians(t); a.poly([(12, 12)] + [(12 + 5.6 * math.cos(r + d), 12 + 5.6 * math.sin(r + d)) for d in (-.5, 0, .5)], "black", 0)
        a.ball(12, 12, 1.2, 1.2, "black")
    elif kind == "fuel": a.poly([(12, 7), (15, 12), (14, 16), (10, 16), (9, 12)], "fire", 3); a.poly([(12, 11), (13.6, 14), (12, 16), (10.6, 14)], "red", 1)
    else: a.speckle("leather", 0, .18, 2); a.ball(14, 9, 1.8, 1.8, "black")
    return a.done()

def crate():
    a = Art(32, 32); a.box(16, 16, 27, 27, "leather", lift=.1)
    for y in (7, 13, 19, 25): a.line(4, y, 27, y, "leather", 0)
    a.box(16, 16, 4, 31, "coat", turn=45, lift=-.05)
    a.box(16, 4.6, 27, 4, "coat"); a.box(16, 27.4, 27, 4, "coat"); a.box(4.6, 16, 4, 27, "coat"); a.box(27.4, 16, 4, 27, "coat")
    a.dots([(4, 4), (27, 4), (4, 27), (27, 27)], "steel", 3)
    return a.done()

def wreck():
    a = Art(48, 80)
    for x, y in ((8, 19), (40, 19), (8, 60)): tyre(a, x, y, 7, 13)
    a.box(24, 40, 34, 70, "blue", round_=8, bevel=2.2, lift=-.12); a.box(24, 17, 26, 19, "blue", round_=4, lift=-.05)
    a.box(24, 44, 26, 28, "blue", round_=4, lift=0)
    a.poly([(12, 33), (36, 33), (33, 27), (15, 27)], "black", 1); a.poly([(13, 57), (35, 57), (32, 63), (16, 63)], "black", 1)
    for q in ((17, 28, 22, 32), (22, 32, 30, 29), (22, 32, 19, 33)): a.line(*q, "steel", 3)
    rng = np.random.default_rng(5)
    for _ in range(13): x, y = rng.uniform(9, 39), rng.uniform(8, 73); a.ball(x, y, rng.uniform(1.5, 4), rng.uniform(1.5, 4), "rust", lift=-.05, flat=.4)
    a.speckle("rust", 1, .07, 9); a.ball(28, 16, 5, 4, "black"); a.ball(28, 16, 2.6, 2, "rust")
    a.ball(12, 7, 2.4, 1.6, "steel"); a.ball(36, 7, 2.4, 1.6, "black"); a.line(9, 40, 9, 52, "blue", 0); a.line(38, 40, 38, 52, "blue", 0)
    for x, y in ((20, 45), (23, 47), (27, 44), (29, 49)): a.dots([(x, y)], "black", 0); a.dots([(x - 1, y)], "steel", 3)
    return a.done()

def skull():
    a = Art(24, 24); a.rod(5, 19, 19, 13, 1.4, "bone", lift=-.1); a.rod(5, 13, 19, 19, 1.4, "bone", lift=-.1)
    for x, y in ((4, 12), (20, 12), (4, 20), (20, 20)): a.ball(x, y, 1.9, 1.9, "bone")
    a.ball(12, 10, 6.2, 6, "bone"); a.box(12, 16, 7, 4, "bone")
    a.ball(9.4, 11, 1.7, 1.7, "black"); a.ball(14.6, 11, 1.7, 1.7, "black"); a.dots([(11, 14), (12, 14), (10, 17), (12, 17), (14, 17)], "black", 0)
    return a.done()

def sandbags():
    a = Art(64, 24)
    for x in (9, 24, 39, 54): a.ball(x, 16, 7.8, 5.2, "coat"); a.line(x - 5, 16, x - 3, 16, "coat", 0)
    for x in (16, 31, 46): a.ball(x, 8.5, 7.8, 5.2, "coat", lift=.06); a.line(x + 3, 8, x + 5, 8, "coat", 0)
    return a.done()

def pickup(kind):
    a = Art(24, 24)
    if kind == "med":
        a.box(12, 13, 19, 15, "bone", round_=2, lift=.05); a.box(12, 4.6, 7, 2.4, "steel"); a.box(12, 13, 4, 11, "red", bevel=.5); a.box(12, 13, 11, 4, "red", bevel=.5)
    elif kind == "ammo":
        a.box(12, 14, 19, 14, "olive", lift=.03)
        for x in (6, 10, 14, 18): a.box(x, 7.5, 2.8, 8, "hazard", bevel=.8); a.ball(x, 3.8, 1.4, 2, "rust")
        a.box(12, 16, 12, 4, "hazard", bevel=.6)
    else:
        a.box(12, 13.5, 16, 18, "red", round_=2); a.line(6, 7, 17, 20, "red", 0); a.line(17, 7, 6, 20, "red", 0); a.box(9, 3.6, 8, 2.4, "red"); a.box(18, 4, 3, 5, "hazard")
    return a.done()

# ---- Fire and light. They are drawn with ADD or see-through, so they have no outline ----------------
def blob_field(n, seed, size, spread, grow):
    rng = np.random.default_rng(seed); y, x = np.mgrid[0:size, 0:size] + .5; f = np.full((size, size), -1.0)
    for _ in range(n):
        t, d = rng.uniform(0, 2 * math.pi), spread * math.sqrt(rng.random())
        r = grow * rng.uniform(.6, 1.2)
        f = np.maximum(f, 1 - np.hypot(x - size / 2 - d * math.cos(t), y - size / 2 - d * math.sin(t)) / r)
    return f

def boom(k):
    a = Art(64, 64); f = blob_field(16, 11, 64, [4, 12, 18, 21, 23, 25][k], [9, 14, 13, 11, 9, 6][k])
    rough = (noise(64, 9, 5) - .5) * .55 + (noise(64, 17, 6) - .5) * .35
    heat = np.clip(f * [1.5, 1.15, 1.15, 1.2, 1.2, 1.1][k] + [.3, .08, -.1, -.28, -.45, -.62][k] + rough, -1, .99); m = f + rough * .5 > 0
    smoke = heat < 0; ramp = np.array(RAMPS["fire"], np.uint8)
    a.rgb[m] = ramp[(np.clip(heat * 1.05, 0, .99) * 5).astype(int)][m]
    a.rgb[m & smoke] = np.array(RAMPS["black"], np.uint8)[np.clip(((f + rough) * 7).astype(int), 0, 3)][m & smoke]; a.on = m
    rng = np.random.default_rng(3)
    if k: a.dots([(32 + (12 + 4 * k) * rng.uniform(.8, 1.3) * math.cos(t), 32 + (12 + 4 * k) * rng.uniform(.8, 1.3) * math.sin(t)) for t in rng.uniform(0, 6.28, 14)], "fire", max(1, 4 - k))
    return a.done(False)

def flash(k):
    a = Art(24, 32); r = [1, .7][k]
    for t, l in ((-90, 27), (-125, 14), (-55, 14), (-155, 8), (-25, 8)):
        q = math.radians(t)
        for w, lv in ((3.6, 2), (2.2, 3), (1.1, 4)): a.rod(12, 27, 12 + l * r * w / 3.6 * math.cos(q), 27 + l * r * w / 3.6 * math.sin(q), w, "fire", r1=.4); a_l = lv
    y, x = np.nonzero(a.on); d = np.hypot(x - 11.5, y - 26.5)
    for i, j, e in zip(x, y, d): a.rgb[j, i] = RAMPS["fire"][4 if e < 6 * r else 3 if e < 12 * r else 2 if e < 19 * r else 1]
    return a.done(False)

def shot(kind):
    a = Art(8, 16)
    if kind == "bullet":
        a.rod(4, 4, 4, 12, 1.9, "fire"); a.line(3, 2, 3, 7, "fire", 4); a.line(4, 2, 4, 9, "fire", 3); a.line(3, 11, 3, 14, "fire", 1); a.line(4, 11, 4, 14, "fire", 1)
    else: a.ball(4, 6, 3.4, 4.2, "toxic"); a.ball(3.4, 4.6, 1.4, 1.5, "toxic", lift=.4); a.dots([(3, 12), (4, 14)], "toxic", 2)
    return a.done(False)

# ---- Ground, 64 x 64, whose edges meet --------------------------------------------------------------
def noise(size, cells, seed):
    g = np.random.default_rng(seed).random((cells, cells)); t = (np.arange(size) + .5) * cells / size
    i = t.astype(int); f = t - i; f = f * f * (3 - 2 * f); j = (i + 1) % cells; F = f[:, None]
    return (g[i][:, i] * (1 - f) + g[i][:, j] * f) * (1 - F) + (g[j][:, i] * (1 - f) + g[j][:, j] * f) * F

def crack(a, x, y, t, n, mat, rng):
    for _ in range(n):
        a.dots([(x % a.w, y % a.h)], mat, 0)
        if rng.random() < .5: a.dots([((x + 1) % a.w, (y + 1) % a.h)], mat, 3)
        t += rng.uniform(-.6, .6); x += math.cos(t); y += math.sin(t)
        if rng.random() < .05 and n > 14: crack(a, x, y, t + rng.choice([-1, 1]), n // 3, mat, rng)

def ground(kind, seed):
    a = Art(64, 64); a.on[:] = True; rng = np.random.default_rng(seed)
    n = .5 * noise(64, 4, seed) + .3 * noise(64, 9, seed + 1) + .2 * rng.random((64, 64)); mat = "road" if kind == "road" else "dirt"
    lv = np.clip(((n - .3) * 2.5).clip(0, .99) * 2 + 1, 0, 2).astype(int); a.rgb[:] = np.array(RAMPS[mat], np.uint8)[lv]
    for _ in range(3 if kind == "road" else 5): crack(a, rng.uniform(0, 64), rng.uniform(0, 64), rng.uniform(0, 6.3), 30, mat, rng)
    if kind == "dirt":
        for _ in range(9): x, y = rng.uniform(3, 60), rng.uniform(3, 60); a.ball(x, y, rng.uniform(.9, 2.2), rng.uniform(.8, 1.6), "coat", lift=-.2)
    if kind == "line":
        pass
    return a.done(False)

def stripe():
    a = Art(8, 32); a.box(4, 16, 6, 30, "hazard", bevel=0, lift=-.35); m = np.random.default_rng(1).random((32, 8)) < .33; a.on &= ~m
    return a.done(False)

def puddle():
    a = Art(64, 48); y, x = np.mgrid[0:48, 0:64] + .5; f = np.full((48, 64), -1.0)
    for cx, cy, rx, ry in ((26, 24, 21, 15), (42, 28, 16, 12), (32, 14, 13, 9), (13, 34, 7, 5)):
        f = np.maximum(f, 1 - np.hypot((x - cx) / rx, (y - cy) / ry))
    f += (noise(64, 11, 4)[:48] - .5) * .25; swirl = noise(64, 7, 9)[:48] + .35 * (noise(64, 16, 2)[:48] - .5)
    lv = np.where(f < .07, 0, np.where(f < .16, 1, 1 + (swirl > .42) + (swirl > .68)))      # Scum on dark water
    a.on = f > 0; a.rgb[a.on] = np.array(RAMPS["slime"], np.uint8)[lv][a.on]
    for cx, cy in ((20, 21), (37, 28), (45, 31), (30, 13), (27, 32)):                           # Bubbles
        a.dots([(cx, cy), (cx + 1, cy + 1)], "slime", 3); a.dots([(cx, cy - 1)], "slime", 4); a.dots([(cx + 1, cy)], "slime", 0)
    return a.done(False)


SPRITES = {}
def make():
    s = SPRITES
    for i in range(4): s[f"survivor_legs{i}"] = legs(i, "olive")
    s["survivor"], s["survivor_fire"] = survivor(), survivor(True)
    for i in range(4): s[f"raider_legs{i}"] = legs(i, "leather")
    s["raider"], s["raider_fire"] = raider(), raider(True)
    for i in range(4): s[f"hound{i}"] = hound(i)
    for i in range(4): s[f"mutant{i}"] = mutant(i)
    s["buggy"], s["turret"], s["rig"], s["wreck"] = buggy(), turret(), rig(), wreck()
    for k in ("fuel", "toxic", "rust"): s[f"barrel_{k}"] = barrel(k)
    s["crate"], s["sandbags"], s["skull"], s["puddle"] = crate(), sandbags(), skull(), puddle()
    for k in ("med", "ammo", "fuel"): s[f"pick_{k}"] = pickup(k)
    s["bullet"], s["spit"], s["flash0"], s["flash1"] = shot("bullet"), shot("spit"), flash(0), flash(1)
    for i in range(6): s[f"boom{i}"] = boom(i)
    s["dirt0"], s["dirt1"], s["road0"], s["road1"], s["stripe"] = ground("dirt", 1), ground("dirt", 8), ground("road", 3), ground("road", 6), stripe()

def scene():
    """What the game could look like: 320 x 240, shown twice as large."""
    im = Image.new("RGBA", (320, 240)); s = SPRITES
    for y in range(0, 240, 64):
        for x in range(0, 320, 64): im.paste(s[("road" if 96 <= x + 32 < 224 else "dirt") + str((x // 64 + y // 64) % 2)], (x, y))
    for y in range(-8, 240, 48): im.alpha_composite(s["stripe"], (124, max(y, 0)))
    def put(n, x, y, turn=0, size=1.0, alpha=1.0, add=False, shadow=0):
        p = s[n]
        if size != 1: p = p.resize((max(1, round(p.width * size)), max(1, round(p.height * size))), Image.NEAREST)
        p = p.rotate(-turn, Image.NEAREST, expand=True); a = np.array(p).astype(float); x0, y0 = round(x - p.width / 2), round(y - p.height / 2)
        base = np.array(im).astype(float)
        def blend(px, ox, oy, k, plus):
            ys, xs = np.nonzero(px[..., 3]); 
            for j, i in zip(ys, xs):
                v, u = j + oy, i + ox
                if 0 <= v < 240 and 0 <= u < 320: base[v, u, :3] = np.minimum(255, base[v, u, :3] * (1 if plus else 1 - k) + px[j, i, :3] * k)
        if shadow: sh = a.copy(); sh[..., :3] = 0; blend(sh, x0 + shadow, y0 + shadow, .45, False)
        blend(a, x0, y0, alpha, add); im.paste(Image.fromarray(base.astype(np.uint8), "RGBA"))
    put("puddle", 276, 196); put("skull", 30, 118, 20); put("wreck", 42, 52, 24, shadow=3); put("sandbags", 60, 176, -8, shadow=2)
    put("barrel_toxic", 254, 160, shadow=2); put("barrel_rust", 22, 200, shadow=2); put("barrel_fuel", 292, 146, shadow=2); put("crate", 20, 226, 10, shadow=2); put("pick_med", 88, 214, shadow=1); put("pick_ammo", 206, 222, shadow=1)
    put("rig", 160, 52, 180, shadow=4); put("turret", 160, 34, 200, .8, shadow=2)
    put("mutant1", 262, 92, 225, shadow=3); put("hound0", 214, 150, 230, shadow=2); put("hound2", 80, 126, 150, shadow=2)
    for n, x, y, t in (("raider", 98, 70, 165), ("raider_fire", 288, 34, 215)): put("raider_legs1", x, y, t, shadow=2); put(n, x, y, t)
    put("survivor_legs1", 150, 190, 10, shadow=2); put("survivor_fire", 150, 190, 32); put("flash0", 173, 157, 32, 1, 1, True)
    for d in (52, 74, 96): put("bullet", 154 + d * .53, 188 - d * .85, 32, 1, 1, True)
    for x, y in ((230, 118), (214, 134)): put("spit", x, y, 235)
    put("boom1", 66, 24, 0, 1, .95); put("boom3", 226, 30, 40, .8, .8)
    return im.convert("RGB")

def sheet():
    rows, row, w = [], [], 0
    for n, p in SPRITES.items():
        if w + p.width + 8 > 480: rows.append(row); row, w = [], 0
        row.append(p); w += p.width + 8
    rows.append(row); h = sum(max(p.height for p in r) + 8 for r in rows)
    im = Image.new("RGBA", (488, h + 8), (74, 66, 72, 255)); y = 8
    for r in rows:
        x, k = 8, max(p.height for p in r)
        for p in r: im.alpha_composite(p, (x, y + (k - p.height) // 2)); x += p.width + 8
        y += k + 8
    return im.convert("RGB")

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); make(); total = 0
    for n, p in SPRITES.items():
        p.save(f"{out}/{n}.png"); total += p.width * p.height // (1 if n == "rig" else 2)
        a = np.array(p); assert len(np.unique(a[a[..., 3] > 0][:, :3], axis=0)) <= (255 if n == "rig" else 15), n
    for n, im, k in (("sheet", sheet(), 3), ("scene", scene(), 4)): im.resize((im.width * k, im.height * k), Image.NEAREST).save(f"{out}/{n}.png")
    print(f"{len(SPRITES)} sprites, {total} bytes of textures")
