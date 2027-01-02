#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What stands in the water the second time that Charon crosses the Styx: the place of the first crossing (charon_dawn.py), and the first signs that it won't
stay so. The light is a little stale, the large temple has two cracks, the makers' first pipe runs, a second one drives a small wheel, and between the white
columns stands the stump of the first one of brick, its scaffold around it. The water's glow, and what has wilted, are sprites: charon_river_image.py."""
import math, collections
import numpy as np
from charon_dawn import Dawn, noise, grey, textures, HOLES, ADD, EYE, FO, SEA, FAR, SUN, ALL
STALE = .30                                         # How far its light is from the morning's to what it will be
def between(a, b): return tuple((p, tuple(x + (y - x) * STALE for x, y in zip(c, d))) for (p, c), (_, d) in zip(a, b))
WASTE, BRICK, IRON, WOOD = np.array((150, 222, 50.)), np.array((.62, .47, .40)), np.array((.66, .54, .44)), np.array((.72, .54, .38))
def more():
    """Brick, iron, a pipe's mouth, cracks, and what runs, in four pictures that follow one another."""
    r = np.random.default_rng(21); t = {}; y, x = np.mgrid[:128, :128]; line = y // 8
    a = 118 * (1 + .16 * noise(r, 128, 128, 7) + .06 * r.normal(size=(128, 128))) * (1 + .13 * r.normal(size=(16, 8)))[line, (x + line % 2 * 8) // 16 % 8]; a[(y % 8 == 0) | ((x + line % 2 * 8) % 16 == 0)] *= .5; t["brick"] = grey(np.clip(a, 1, 255))
    t["iron"] = np.clip(grey(112 * (1 + .12 * noise(r, 32, 32, 2))) * (1.1, .96, .84), 1, 255)
    a = np.full((64, 64, 3), -1.); r = np.random.default_rng(8)
    for x, y, d, n in ((30, 0, 1.5, 64), (30, 22, .3, 30), (34, 34, 2.7, 26), (22, 40, 2.3, 20), (48, 0, 1.7, 30)):
        for k in range(n): u, v = int(x) & 63, min(63, int(y)); a[v, u] = (40, 38, 46); a[v, (u + 1) & 63] = (62, 58, 66); d = np.clip(d + r.normal() * .35, .2, 2.9); x += math.cos(d) * 1.1; y = min(63, y + math.sin(d))
    t["crack"] = a; r = np.random.default_rng(5); y, x = np.mgrid[:64, :32]; f = np.fft.rfft2(r.normal(size=(2, 64, 32))); v, u = np.fft.fftfreq(64)[:, None], np.fft.rfftfreq(32)[None]
    n, fine = (q / q.std() for q in (np.fft.irfft2(f[k] * np.exp(-2 * np.pi ** 2 * ((v * a) ** 2 + (u * b) ** 2)), (64, 32)) for k, (a, b) in enumerate(((9, 1.5), (3.5, .7)))))          # Long threads
    for k in range(4): a = grey(np.clip(98 + 24 * n + 20 * fine + 46 * np.exp(-((x - 15.5) / 6) ** 2), 30, 255)); a[np.abs(x - 15.5) > 13 + 1.3 * np.sin(y / 64 * 4 * np.pi) + .7 * fine] = -1; t[f"fall{k}"] = np.roll(a, 16 * k, 0)
    return t
class River(Dawn):
    WHEEL = (30.6, 2.3, 23., 1.7)                   # Where its middle is, how high, how far away, and how large
    NAME, MIRROR, TURN = "RIVER2", .74, {n: (30.6, 2.04, 21.5) for n in ("wheel", "wheel_m")}
    GROUPS = collections.OrderedDict(near=(128, 1.), sky=(8, 0.), far=(40, 6.), temple=(128, 1.), wheel=(128, 1.), wheel_m=(128, 1.), ripples=(128, 1.))
    SKY = between(Dawn.SKY, ((0, (34, 40, 66)), (.30, (74, 82, 106)), (.58, (132, 128, 128)), (.80, (192, 166, 124)), (1, (228, 206, 142))))
    DEEP = between(Dawn.DEEP, ((0, (180, 170, 132)), (.35, (80, 112, 112)), (1, (24, 58, 64))))
    MIST, DARK, HALF, LIT = (a + (np.array(b, float) - a) * STALE for a, b in ((Dawn.MIST, (206, 186, 144)), (Dawn.DARK, (88, 90, 108)), (Dawn.HALF, (166, 160, 152)), (Dawn.LIT, (232, 216, 180))))
    def __init__(self):
        self.t = {**textures(), **more()}; self.solid, self.leaves, self.light = [], [], []; self.rng = np.random.default_rng(4); self.group = "near"
        for c in ((-9.6, 16, .66, 12, 0, 3.5, 7, "near"), (8.9, 18.5, .66, 8, 1, 2, 7, "near"), (-7, 34, .62, 9, 1, 1.8, 4, "mid"), (5.4, 36, .62, 11.5, 0, 0, 4, "mid"), (26.6, 37, .62, 11.5, 0, 0, 4, "mid"), (33, 38, .62, 11.5, 0, 1.5, 4, "mid"), (40, 36, .62, 7, 1, 2, 4, "mid"),
                  (-36, 75, .6, 11.5, 0, 0, 4, "far"), (-7.2, 75, .6, 11.5, 0, 0, 4, "far"), (-.7, 75, .6, 11.5, 0, 0, 4, "far"), (59, 75, .6, 11.5, 0, 0, 4, "far")): self.column(*c)
        self.beam(26.6, 33, 37, 12.2); self.beam(-7.2, -.7, 75, 12.2); self.cracks(-9.6, 16, .67, .67, 4.5, 8.5, 5)
        self.group = "temple"; self.temple(-16, 62, 6, 5, 3); self.temple(13.8, 26.5, 8, 8, 4); self.cracks(13.8, 26.5, 5.015, 5.015 * math.cos(.42), 8.21, 8.21 + 3.7 * math.sin(.42), 8, 4, (2, 5)); self.group = "far"
        for x, z, wide, high, trees, tint, haze in ((-210, 620, 170, 17, (-.8, .3), (128, 120, 138), .30), (262, 600, 120, 20, (-.72, .05, .6), (116, 112, 128), .26), (560, 640, 130, 18, (-.2, .6), (124, 118, 134), .30)): self.island(x, z, wide, high, trees, np.array(tint, float), haze)
        self.group = "near"; self.stump(20.9, 17.2, 1.05, 2.5); self.spout(3.4, 27, 3.1, .11); self.small_wheel(*self.WHEEL)
        self.group = "sky"; s = FAR / FO; x, y = (SUN[0] - 320) * s, (SEA - SUN[1]) * s + EYE
        self.sheet(self.solid, x - 38 * s, x + 38 * s, y - 38 * s, y + 38 * s, FAR, (250, 226, 170), "sun", flags=HOLES, mirror=1, rows=999)
        self.sheet(self.light, x - 150 * s, x + 150 * s, EYE, y + 120 * s, FAR - 20, (44, 34, 8), "glow", flags=ADD | HOLES, uv=[(0, 0), (127.9, 0), (127.9, 76), (0, 76)], mirror=1, rows=999)
        self.sheet(self.light, x - 46 * s, x + 46 * s, -230 * s, 60 * s, FAR - 30, (54, 42, 14), "glow", flags=ADD | HOLES)
    def quad(self, to, *a, **k):
        m = len(to); super().quad(to, *a, **k)
        if self.group == "wheel":
            for q in to[m + 1:]: q["ways"] = ["wheel_m"] * 4                       # In the water it turns the other way
    def cracks(self, x, z, r0, r1, y0, y1, n, often=1, strips=None):
        """strips: only these of the n"""
        m = len(self.leaves); self.drum(x, z, r0, r1, y0, y1, "crack", n, to=self.leaves, v=lambda y: np.clip((y1 - y) / (y1 - y0) * 63.9, 0, 63.9), green=True); new = self.leaves[m:]
        for q in new: u = np.array(q["uv"], float); u[:, 0] *= often; u[:, 0] -= np.floor(u[:, 0].min() / 64) * 64; q["uv"] = u
        self.leaves[m:] = [q for k, q in enumerate(new) if strips is None or k in strips]
    def paint(self, first, c):
        for q in self.solid[first:]: q["c"] = np.clip(q["c"] * c, 0, 255)
    def stump(self, x, z, r, top):
        m = len(self.solid); v = lambda y: (20 - y) * 52; n = 7; tops = top + self.rng.uniform(-.5, .2, n + 1)
        self.drum(x, z, r * 1.3, r * 1.02, 0, 1.3, "brick", n, 1, v=v, rows=999); self.drum(x, z, r * 1.02, r, 1.3, top, "brick", n, 1, v=v, rows=90, tops=tops); self.paint(m, BRICK); m = len(self.solid)
        for s in (-1, 1): self.sheet(self.solid, x + s * 1.75 - .07, x + s * 1.75 + .07, 0, top + .9, z - 1.3, [self.lit(e, 3, z) for e in (-.2, .6, .6, -.2)], "iron", mirror=1, rows=999)
        for y in (1.6, 3.1): self.sheet(self.solid, x - 2.1, x + 2.1, y, y + .13, z - 1.35, self.lit(.2, y, z), "iron", uv=[(0, 0), (60, 0), (60, 3), (0, 3)], mirror=1, rows=999)
        self.paint(m, np.array((.74, .60, .46)))
    def run(self, x, z, up, w, to=0.):
        u = (up - to) * 64 / (w * 11); self.quad(self.leaves, [(x - w, up, z - .2), (x + w, up, z - .2), (x + w * 1.15, to, z - .5), (x - w * 1.15, to, z - .5)], WASTE * .9, "fall0", [(0, 0), (31.9, 0), (31.9, u), (0, u)], HOLES, 1, 60.)
        if not to: self.sheet(self.light, x - w * 8, x + w * 8, -w * 2.4, w * 2.4, z - .6, WASTE * .34, "glow", flags=ADD | HOLES)
    def spout(self, x, z, high, w, to=0.):
        """A pipe like the single one of the first crossing, but it runs."""
        m = len(self.solid); self.drum(x, z, .17, .17, 0, high, "iron", 3, 1, rows=999)
        for a, b, y0, y1 in ((-.21, .21, high - .02, high + .34), (-.85, -.21, high, high + .32), (-.95, -.81, high - .06, high + .38)): self.sheet(self.solid, x + a, x + b, y0, y1, z - .18, [self.lit(e, high, z) for e in (.5, .5, -.8, -.8)], "iron", mirror=1, rows=999)
        self.paint(m, IRON); self.run(x - .9, z - .05, high + .05, w, to)
    def small_wheel(self, x, y, z, r):
        self.spout(x + 1.5, z, y + r + .75, .08, y + r - .1); self.run(x - r + .1, z - .7, y + .1, .09)
        for s in (-1, 1): self.quad(self.solid, [(x - .12, y + .2, z - .95), (x + .12, y + .2, z - .95), (x + s * 1.3 + .14, 0, z - .95), (x + s * 1.3 - .14, 0, z - .95)], self.lit(0, 2, z) * WOOD * .8, "iron", mirror=1, rows=999)
        self.group = "wheel"; n = 8; f, g = z - .7, z + .7; at = lambda rr, q, zz: (x + rr * math.sin(q), y + rr * math.cos(q), zz); lit, dim, sun = (self.lit(e, 3, z) * WOOD for e in (.3, -.8, 1)); uv, arm = [(0, 0), (20, 0), (20, 6), (0, 6)], [(0, 0), (4, 0), (4, 31), (0, 31)]
        for k in range(n):
            a, b = (2 * math.pi * (k + e) / n for e in (0, 1)); self.quad(self.solid, [at(r, a, f), at(r, b, f), at(r * .82, b, f), at(r * .82, a, f)], lit, "iron", uv, 0, 1, 999); self.quad(self.solid, [at(r, a, g), at(r, b, g), at(r * .82, b, g), at(r * .82, a, g)], dim, "iron", uv)
            self.quad(self.solid, [at(r * 1.12, a, f), at(r * 1.12, a, g), at(r * .72, a, g), at(r * .72, a, f)], [sun, dim, dim, sun], "iron", uv, 0, 1, 999)                  # A board
            if k % 2 == 0: self.quad(self.solid, [at(r * .84, a - .05, f), at(r * .84, a + .05, f), at(.16, a + .5, f), at(.16, a - .5, f)], lit * .85, "iron", arm, 0, 1, 999)
        self.group = "near"
