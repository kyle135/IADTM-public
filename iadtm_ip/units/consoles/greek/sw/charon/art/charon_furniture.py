#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The hospital's furniture: solid things with rounded edges, lit from the upper left, out of worn metal, cloth, leather and wood.

Everything is in dots: x across, y from the back to the front, z up. It is seen from the front and above, so that a step to the front is as long
on the screen as a step down. Each thing has the size that it had as a Block in charon_hospital.py, and draw() the same edge of one dot.

    charon_furniture.py                      writes the pictures that the game uses into pictures/; the build only reads them. Those that end in clean are for
                                            where nobody has been yet

Made again only when something here changes. pictures/labs is for a level that isn't there yet: people in vats and a pot of what is left of them.
"""
import concurrent.futures, math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
SS = 4                                                 # Rays for a dot, each way
F = np.float32
WEAR = [1.0]                                           # How much time has done to it: 0 where nobody has been, and then there is no blood either
_g = np.random.default_rng(4); _N = _g.random((32, 32, 32)).astype(F)
def noise(p, s, o=0.0):
    """Smooth, 0 to 1, a lump about every s dots (one number, or three)."""
    q = p / np.asarray(s, F) + o; i = np.floor(q).astype(np.int32); f = q - i; f = f * f * (3 - 2 * f); i &= 31; j = (i + 1) & 31; x, y, z = f[:, 0], f[:, 1], f[:, 2]; a, b, c, d, e, g = i[:, 0], i[:, 1], i[:, 2], j[:, 0], j[:, 1], j[:, 2]
    u = (_N[a, b, c] * (1 - x) + _N[d, b, c] * x) * (1 - y) + (_N[a, e, c] * (1 - x) + _N[d, e, c] * x) * y; v = (_N[a, b, g] * (1 - x) + _N[d, b, g] * x) * (1 - y) + (_N[a, e, g] * (1 - x) + _N[d, e, g] * x) * y; return u * (1 - z) + v * z
def rough(p, s, o=0.0): return .5 * noise(p, s, o) + .3 * noise(p, np.asarray(s, F) / 2.1, o + 3) + .2 * noise(p, np.asarray(s, F) / 4.3, o + 7)
def step(x, a, b): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
SUN = unit(np.array([-.62, .42, .80], F)); EYE = unit(np.array([0, 1, 1], F)); HALF = unit(SUN + EYE)

# What a thing is made of: its colour, how much it shines, how hard that is; and what is done to it in paint()
MATTER = {"steel": ((112, 118, 120), .34, 18), "dark": ((40, 43, 48), .22, 16), "paint": ((96, 108, 108), .16, 14), "green": ((62, 88, 82), .14, 12), "red": ((104, 30, 26), .16, 14), "cream": ((140, 136, 120), .14, 12),
          "sheet": ((158, 156, 144), .0, 1), "blanket": ((76, 98, 104), .0, 1), "teal": ((38, 84, 82), .10, 9), "curtain": ((66, 96, 92), .03, 4), "leather": ((88, 48, 26), .22, 10), "wood": ((92, 62, 40), .10, 9), "oak": ((66, 42, 28), .10, 9),
          "china": ((166, 166, 156), .36, 30), "rubber": ((26, 27, 30), .08, 6), "skin": ((126, 116, 98), .05, 6), "glass": ((34, 48, 54), .6, 40), "clay": ((104, 56, 34), .05, 5), "leaf": ((58, 70, 34), .06, 6), "dry": ((98, 82, 44), .03, 4),
          "glow": ((88, 150, 60), 0, 1), "paper": ((164, 158, 138), 0, 1), "bag": ((120, 138, 104), .4, 26), "earth": ((36, 26, 20), 0, 1), "tar": ((14, 14, 17), .05, 5), "brass": ((132, 104, 56), .3, 16), "amber": ((140, 78, 24), .3, 20), "white": ((160, 160, 152), .12, 10),
          "yellow": ((142, 106, 30), .12, 12), "card": ((116, 86, 54), .02, 3), "slime": ((74, 104, 40), .34, 26), "slimy": ((96, 112, 72), .2, 14), "orange": ((136, 66, 24), .12, 10), "gore": ((96, 20, 18), .34, 20), "soup": ((110, 74, 30), .3, 24), "lead": ((58, 70, 80), .1, 9)}
CLOTH = ("sheet", "blanket", "curtain")
BLOOD = np.array((74, 9, 9), F)

class Thing:
    def __init__(self, w, d, h, seed=1): self.w, self.d, self.h, self.p, self.blots, self.signs, self.seed = w, d, h, [], [], [], seed
    # Each part: (a function that says how far away it is, its edges in x, y and z, what it is made of)
    def box(self, x0, x1, y0, y1, z0, z1, m, r=1.0):
        c, e = np.array([(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2], F), np.array([(x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2], F); r = min(r, float(e.min()) * .98)
        def f(p): q = np.abs(p - c) - (e - r); return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - r
        self.p.append((f, (x0, x1, y0, y1, z0, z1), m)); return self
    def rod(self, a, b, r, m, r2=None):
        """From a to b, round, and r2 thick at b."""
        a, b = np.array(a, F), np.array(b, F); k = b - a; n = float(k @ k); r2 = r if r2 is None else r2; R = max(r, r2)
        def f(p): t = np.clip((p - a) @ k / n, 0, 1); return np.linalg.norm(p - a - t[:, None] * k, axis=-1) - (r + (r2 - r) * t)
        lo, hi = np.minimum(a, b) - R, np.maximum(a, b) + R; self.p.append((f, (lo[0], hi[0], lo[1], hi[1], lo[2], hi[2]), m)); return self
    def drum(self, x, y, z0, z1, r, m, r2=None, edge=.8, flat=1.0):
        """Round, and standing: r at its foot, r2 at its top. flat: how deep for its width."""
        r2 = r if r2 is None else r2; R = max(r, r2)
        def f(p): q = np.hypot(p[:, 0] - x, (p[:, 1] - y) / flat) - (r + (r2 - r) * np.clip((p[:, 2] - z0) / (z1 - z0), 0, 1)) + edge; v = np.abs(p[:, 2] - (z0 + z1) / 2) - (z1 - z0) / 2 + edge; return (np.hypot(np.maximum(q, 0), np.maximum(v, 0)) + np.minimum(np.maximum(q, v), 0) - edge) * min(1, flat)
        self.p.append((f, (x - R, x + R, y - R * flat, y + R * flat, z0, z1), m)); return self
    def tube(self, x, y, z0, z1, r, m, t=1.2, flat=1.0, edge=.7):
        """A round wall, open above and below: r to its middle, 2t thick."""
        R = r + t; k = min(1, flat)
        def f(p): q = np.abs(np.hypot(p[:, 0] - x, (p[:, 1] - y) / flat) - r) - t + edge; v = np.abs(p[:, 2] - (z0 + z1) / 2) - (z1 - z0) / 2 + edge; return (np.hypot(np.maximum(q, 0), np.maximum(v, 0)) + np.minimum(np.maximum(q, v), 0) - edge) * k
        self.p.append((f, (x - R, x + R, y - R * flat, y + R * flat, z0, z1), m)); return self
    def ball(self, x, y, z, a, b, c, m, lumps=0.0, s=5):
        """With three half axes. lumps: how uneven."""
        C, E = np.array([x, y, z], F), np.array([a, b, c], F)
        def f(p): q = np.linalg.norm((p - C) / E, axis=-1); return q * (q - 1) / np.maximum(np.linalg.norm((p - C) / (E * E), axis=-1), 1e-3) * .9 - (lumps * (noise(p, s, self.seed) - .5) if lumps else 0)
        g = lumps / 2; self.p.append((f, (x - a - g, x + a + g, y - b - g, y + b + g, z - c - g, z + c + g), m)); return self
    def soft(self, x0, x1, y0, y1, z0, z1, m, r=3.0, lumps=2.0, s=9):
        """A cushion, a mattress, a blanket."""
        self.box(x0, x1, y0, y1, z0, z1, m, r); f, e, _ = self.p.pop(); o = self.seed * 1.7 + len(self.p); k = lumps
        self.p.append((lambda p: f(p) * .85 - k * (noise(p, s, o) - .5), (x0 - k / 2, x1 + k / 2, y0 - k / 2, y1 + k / 2, z0 - k / 2, z1 + k / 2), m)); return self
    def melt(self, n, k=2.0, m=None):
        """The last n parts become one, and flow into each other."""
        q = self.p[-n:]; del self.p[-n:]; E = np.array([e for _, e, _ in q]); fs = [f for f, _, _ in q]; e = (E[:, 0].min() - k, E[:, 1].max() + k, E[:, 2].min() - k, E[:, 3].max() + k, E[:, 4].min() - k, E[:, 5].max() + k)
        def f(p): D = np.stack([g(p) for g in fs]); d = D.min(0); return d - k * np.log(np.exp(-(D - d) / k).sum(0))
        self.p.append((f, e, m or q[0][2])); return self
    def blood(self, x, y, z, r, runs=0.0, seed=0): self.blots.append((np.array([x, y, z], F), r, runs, seed)); return self
    def sign(self, x0, x1, z0, z1, picture, y0=0, shine=False, worn=.8):
        """A picture on whatever faces us there; shine: it gives light."""
        self.signs.append((x0, x1, z0, z1, np.asarray(picture.convert("RGBA")).astype(F), y0, shine, worn)); return self

    def far(self, p, skip=()):
        d = np.full(len(p), 99, F)
        for f, (x0, x1, y0, y1, z0, z1), _ in self.p:
            k = (p[:, 0] > x0 - 9) & (p[:, 0] < x1 + 9) & (p[:, 1] > y0 - 9) & (p[:, 1] < y1 + 9) & (p[:, 2] > z0 - 9) & (p[:, 2] < z1 + 9)
            if k.any(): d[k] = np.minimum(d[k], f(p[k]))
        return d
    def rays(self):
        """Where the rays end: points, which way they face, how round it is there, and which part it is."""
        W, H = (self.w + 2) * SS, (self.d + self.h + 2) * SS; px, py = (np.arange(W, dtype=F) + .5) / SS - 1, (np.arange(H, dtype=F) + .5) / SS - 1 - self.h; best = np.full((H, W), -99, F); part = np.full((H, W), -1, np.int16)
        for n, (f, (x0, x1, y0, y1, z0, z1), _) in enumerate(self.p):
            a, b = np.searchsorted(px, (x0, x1)); c, d = np.searchsorted(py, (y0 - z1, y1 - z0))
            if a >= b or c >= d: continue
            X, C = np.meshgrid(px[a:b], py[c:d]); X, C = X.ravel(), C.ravel(); y = np.minimum(y1, C + z1) + .3; end = np.maximum(y0, C + z0) - .3; live = np.arange(len(X)); hit = np.zeros(len(X), bool)
            for _ in range(48):
                q = f(np.stack([X[live], y[live], y[live] - C[live]], 1)); near = q < .04; hit[live[near]] = True; y[live] -= np.where(near, 0, np.maximum(q, .03) * .7); live = live[~near & (y[live] > end[live])]
                if not len(live): break
            s = np.s_[c:d, a:b]; y, hit = y.reshape(d - c, b - a), hit.reshape(d - c, b - a) & (y.reshape(d - c, b - a) - C.reshape(d - c, b - a) > -.2); m = hit & (y > best[s]); best[s][m] = y[m]; part[s][m] = n
        on = part >= 0; yy, xx = np.nonzero(on); p = np.stack([px[xx], best[on], best[on] - py[yy]], 1).astype(F); w = part[on]; n = np.zeros_like(p); edge = np.zeros(len(p), F)
        for k in np.unique(w):
            i = np.flatnonzero(w == k); f = self.p[k][0]; q = p[i]; h = .5; mid = f(q); s = -6 * mid
            for a in range(3): e = np.zeros(3, F); e[a] = h; u, v = f(q + e), f(q - e); n[i, a] = u - v; s += u + v
            edge[i] = s / (h * h)
        return on, p, unit(n), edge, w
    def paint(self, p, n, edge, w, dim):
        """What colour it is there, by itself, how much it shines and how hard; and it may bend which way the surface faces."""
        N = len(p); c, shine, hard = np.zeros((N, 3), F), np.zeros(N, F), np.ones(N, F); o = self.seed * 2.3; low = np.exp(-np.maximum(p[:, 2], 0) / 9)
        for m in {self.p[k][2] for k in np.unique(w)}:
            i = np.flatnonzero(np.isin(w, [k for k in np.unique(w) if self.p[k][2] == m])); q = p[i]; col, s, e = MATTER[m]; a = np.tile(np.array(col, F), (len(i), 1)); big = rough(q, 17, o); fine = rough(q, 3.1, o + 5); sh = np.full(len(i), s, F)
            if m in ("brushed", "swing", "iron", "alu", "steel", "paint", "green", "red", "cream", "dark", "brass", "white", "yellow"):
                a *= (.84 + .3 * big)[:, None]; a *= (.94 + .12 * noise(q, (14, 1.1, 1.1), o))[:, None]
                chip = step(np.clip(edge[i] * .55, 0, 1) * .55 + fine * .75 + .18 * low[i], .66, .80) if m not in ("steel", "brass", "brushed", "alu") else 0 * big; bare = np.array((98, 94, 88), F); a += (bare - a) * (chip * .75 * WEAR[0])[:, None]
                rust = step(rough(q, 6, o + 11) + .34 * low[i] + .12 * np.clip(edge[i], 0, 1), .70, .92) * (.8 if m != "dark" else .35) * WEAR[0]; a += (np.array((86, 46, 24), F) * (.7 + .6 * fine)[:, None] - a) * rust[:, None]; sh *= 1 - .8 * rust
                a[:] *= (1 - .32 * WEAR[0] * step(rough(q, (5, 5, 19), o + 2), .5, .8))[:, None]                                       # Grime that has run down
            elif m in CLOTH:
                bend = np.stack([noise(q + np.eye(3, dtype=F)[k] * .8, (7, 11, 9), o) - noise(q - np.eye(3, dtype=F)[k] * .8, (7, 11, 9), o) for k in range(3)], 1) * (2.6 if m != "curtain" else .8); n[i] = unit(n[i] + bend)
                fold = np.stack([noise(q + np.eye(3, dtype=F)[k] * .5, (3.2, 9, 5), o + 9) - noise(q - np.eye(3, dtype=F)[k] * .5, (3.2, 9, 5), o + 9) for k in range(3)], 1) * 1.1; n[i] = unit(n[i] + fold)
                old = step(rough(q, 12, o + 4), .48, .74); a += (np.array((118, 98, 62), F) - a) * (old * (.42 if m == "sheet" else .2) * WEAR[0])[:, None]; a *= (.9 + .2 * fine)[:, None]
            elif m == "leather": crack = step(np.abs(rough(q, 4.5, o) - .5), .0, .035); a *= (1 - (.5 - .5 * crack) * (.2 + .8 * WEAR[0]))[:, None] * (.8 + .4 * big)[:, None]; worn = step(big + .25 * np.clip(edge[i], 0, 1), .62, .85); a += (np.array((126, 88, 58), F) - a) * (.5 * worn * WEAR[0])[:, None]
            elif m in ("wood", "oak", "veneer"): grain = noise(q, (23, 1.3, 1.3), o) * .6 + noise(q, (40, 3.1, 3.1), o + 3) * .4; a *= (.66 + .62 * grain)[:, None]; a *= (.85 + .3 * big)[:, None]; a += (np.array((120, 92, 66), F) - a) * (.4 * WEAR[0] * step(edge[i] * .4 + fine * .6, .55, .8))[:, None]
            elif m == "china": a += (np.array((112, 96, 58), F) - a) * (.6 * WEAR[0] * step(rough(q, (6, 6, 15), o) + .25 * low[i], .52, .84))[:, None]; a *= (.92 + .14 * fine)[:, None]
            elif m in ("leaf", "dry"): a *= (.55 + .9 * fine)[:, None]; a += (np.array((112, 88, 40), F) - a) * (.6 * step(rough(q, 6, o), .55, .75))[:, None]
            elif m == "teal": a *= (.82 + .34 * big)[:, None]; a += (np.array((112, 122, 110), F) - a) * (.4 * WEAR[0] * step(fine + .2 * np.clip(edge[i], 0, 1), .68, .9))[:, None]
            else: a *= (.82 + .3 * big)[:, None] * (.93 + .14 * fine)[:, None]
            c[i], shine[i], hard[i] = a * (1.14 - .14 * WEAR[0]), sh, e
        c *= (1 - .38 * low * step(n[:, 2], .9, .2))[:, None]
        for at, r, runs, sd in self.blots if WEAR[0] else ():
            q = p - at; d = np.linalg.norm(q * np.array([1, 1, .8], F), axis=1) + r * 1.5 * (rough(p, r * .8, sd + 1.5) - .5); m = step(d, r * .92, r * .86)
            m = np.maximum(m, step(np.hypot(q[:, 0], q[:, 1]) + 2.2 * r * (noise(p, 1.9, sd) - .5), r * 1.05, r * .2) * (noise(p, 2.2, sd + 4) > .74))                                                                              # Drops around it
            if runs: m = np.maximum(m, (np.abs(q[:, 0]) < r * .8) * step(noise(p * np.array([1, 0, 0], F), 1.6, sd + 2), .52, .62) * (q[:, 2] < 1) * step(-q[:, 2], runs * 1.05, runs * .6) * (n[:, 1] > .4))
            old = step(d, r * .35, r * .9); c += (BLOOD * (1.15 - .5 * old)[:, None] * (.8 + .4 * rough(p, 4, sd))[:, None] - c) * (m * .93)[:, None]; shine += m * (.30 * (1 - old)); hard = np.where(m > .5, 22, hard)
        light = np.zeros((N, 3), F)
        for x0, x1, z0, z1, pic, y0, glows, worn in self.signs:
            i = np.flatnonzero((p[:, 0] >= x0) & (p[:, 0] < x1) & (p[:, 2] >= z0) & (p[:, 2] < z1) & (n[:, 1] > .6) & (p[:, 1] >= y0)); h, v = pic.shape[:2]
            t = pic[np.clip(((z1 - p[i, 2]) / (z1 - z0) * h).astype(int), 0, h - 1), np.clip(((p[i, 0] - x0) / (x1 - x0) * v).astype(int), 0, v - 1)]; a = t[:, 3:] / 255
            if glows: light[i] = t[:, :3] * a; c[i] *= 1 - a
            else: a = a * (.96 - worn * WEAR[0] * step(rough(p[i], 3.5, o + 21), .58, .70))[:, None]; c[i] += (t[:, :3] - c[i]) * a
        return c, shine, hard, light
    def draw(self, outline=True):
        on, p, n, edge, w = self.rays(); dim = np.ones(len(p), F); flat = n.copy()
        for k, t in ((1.5, .30), (4, .34), (9, .26)): dim -= t * np.clip(1 - np.minimum(self.far(p + flat * k), np.where(flat[:, 2] < .5, np.maximum(p[:, 2], 0) + .6 * k, 99)) / k, 0, 1)                     # Corners, and near the floor
        lit = np.ones(len(p), F); t = np.full(len(p), 1.4, F)
        for _ in range(13): q = self.far(p + flat * .5 + SUN * t[:, None]); lit = np.minimum(lit, np.clip(.5 + 3.2 * q / t, 0, 1)); t += np.clip(q, 1.1, 8)
        c, shine, hard, glow = self.paint(p, n, edge, w, dim); sun = np.maximum(n @ SUN, 0) * (.10 + .90 * lit); sky = .5 + .5 * n[:, 2]
        out = c * (sun[:, None] * np.array((1.02, .98, .90), F) * .86 + (sky * dim)[:, None] * np.array((.40, .45, .52), F) + .07); out += (shine * np.maximum(n @ HALF, 0) ** hard * lit * 150)[:, None] * np.array((1, .98, .92), F)
        out += (np.clip(edge, 0, 1.5) * .05 * (n[:, 2] > .1) * (.3 + .7 * lit))[:, None] * (c + 40); out = out * (.55 + .45 * dim)[:, None] + glow
        H, W = on.shape; a = np.zeros((H, W, 4), F); a[on] = np.c_[out.clip(0, 255), np.ones(len(p), F)]; a = a.reshape(H // SS, SS, W // SS, SS, 4).mean((1, 3)); k = a[..., 3]; r = np.zeros((H // SS, W // SS, 4), np.uint8); m = k > .45; r[m] = np.c_[(a[..., :3][m] / k[m][:, None]), np.full(m.sum(), 255)]
        if outline: e = m.copy(); e[1:] |= m[:-1]; e[:-1] |= m[1:]; e[:, 1:] |= m[:, :-1]; e[:, :-1] |= m[:, 1:]; r[e & ~m] = (12, 11, 14, 190)
        return Image.fromarray(r, "RGBA")


# ---- Pictures on things --------------------------------------------------------------------------------
def letters(t, c, font, k=2):
    """k dots for one of a letter's."""
    q = Image.new("RGBA", (4 * k * len(t), 5 * k))
    for i, ch in enumerate(t):
        if ch != " ":
            for r, row in enumerate(font[ch]):
                for j, v in enumerate(row):
                    if v == "#": q.paste((*c, 255), (k * (4 * i + j), k * r, k * (4 * i + j) + k, k * r + k))
    return q
def words(b, x, z, t, c, font, k=2, y0=0, worn=.8): q = letters(t, c, font, k); return b.sign(x, x + q.width, z - q.height, z, q, y0, False, worn)

# ---- The things ----------------------------------------------------------------------------------------
def bed(font, kind="made"):
    b = Thing(52, 74, 40, {"made": 1, "blood": 2, "body": 3, "empty": 4, "thrown": 5}[kind])
    for x in (4, 48):
        b.rod((x, 2.5, 3), (x, 2.5, 37), 1.5, "steel").rod((x, 71.5, 3), (x, 71.5, 23), 1.5, "steel"); [b.ball(x, y, 1.8, 1.9, 1.9, 1.9, "rubber") for y in (3, 71)]
    b.rod((4, 2.5, 37), (48, 2.5, 37), 1.5, "steel").rod((4, 2.5, 30), (48, 2.5, 30), 1, "steel"); [b.rod((x, 2.5, 17), (x, 2.5, 37), .8, "steel") for x in (13, 22, 30, 39)]
    b.rod((4, 71.5, 23), (48, 71.5, 23), 1.5, "steel"); [b.rod((x, 71.5, 9), (x, 71.5, 23), .8, "steel") for x in (15, 26, 37)]
    b.box(3, 49, 3, 71, 8, 11, "paint", .8).soft(3.5, 48.5, 4, 70, 11, 18.5, "sheet", 3, 1.2)
    b.soft(9, 43, 5.5, 21, 17.5, 23.5, "sheet", 3, 2.5, 7); q = Image.new("RGBA", (10, 7), (164, 158, 138, 255)); [q.putpixel((x, y), (60, 60, 60, 255)) for y in (2, 4) for x in range(2, 8)]; b.box(29, 41, 72, 74, 11, 20, "paper", .3).sign(30, 40, 12, 19, q, 72)
    if kind == "made": b.soft(2.5, 49.5, 31, 71, 12, 20.5, "blanket", 3, 1.8).soft(2.2, 49.8, 29, 37, 13, 21.5, "sheet", 2, 1.4)
    elif kind == "thrown": b.soft(3, 31, 46, 70, 16, 23, "blanket", 3, 6, 6).soft(0, 13, 44, 64, 4, 21, "blanket", 4, 5, 6)
    elif kind == "blood": b.soft(2, 24, 51, 71, 15, 22.5, "blanket", 3, 6, 6).soft(0, 10, 54, 68, 5, 20, "blanket", 3, 4, 6).blood(30, 37, 18, 10, 0, 3).blood(21, 47, 18, 5, 0, 4).blood(41, 69, 18, 4, 11, 6)
    elif kind == "body":                                   # Under a sheet, and it is somebody tall
        b.ball(26, 15, 23, 7.5, 7.5, 7, "sheet", 1.5).ball(26, 32, 20, 15, 15, 8, "sheet", 2.5).ball(26, 46, 19.5, 12, 15, 7, "sheet", 2.5).rod((20, 48, 20), (18, 68, 19), 5.5, "sheet", 4).rod((32, 48, 20), (34, 68, 19), 5.5, "sheet", 4).ball(18, 69, 21, 4, 3.5, 5.5, "sheet", 1).ball(34, 69, 21, 4, 3.5, 5.5, "sheet", 1)
        b.soft(4, 48, 12, 70, 15, 19.5, "sheet", 2, 2.5, 6).rod((43, 40, 18), (49, 44, 16), 2, "skin").rod((49, 44, 16), (50.3, 47, 8), 1.5, "skin").blood(28, 30, 26, 7, 0, 5).blood(24, 13, 29, 3, 0, 8)
    return b
def drip(font): return Thing(22, 14, 76, 3).rod((11, 7, 2), (11, 7, 73), .9, "steel").rod((3, 7, 1.6), (19, 7, 1.6), 1, "steel").rod((11, 1.5, 1.6), (11, 12.5, 1.6), 1, "steel").rod((5, 7, 73), (17, 7, 73), .8, "steel").soft(2.5, 9.5, 6, 9.5, 54, 71, "bag", 1.5, .8).rod((6, 8, 54), (6, 8, 47), .6, "glass").rod((6, 8, 47), (8, 9, 30), .45, "bag").box(8.5, 13.5, 6, 10, 38, 46, "dark", .6)
def monitor(font, k=0):
    b = Thing(34, 20, 62, 5 + (k == 4)); q = Image.new("RGBA", (26, 20), (8, 16, 14, 255)); X = range(1, 25); old = None; c = (176, 40, 30) if k == 4 else (92, 190, 84)
    for x in range(26): [q.putpixel((x, y), (16, 32, 28, 255)) for y in range(20) if x % 6 == 2 or y % 5 == 2]
    for x in X:
        j = (x - k * 6) % 24; y = 11 - (0 if k == 4 else {5: 3, 6: 8, 7: -5, 8: 2}.get(j, 0)); [q.putpixel((x, v), (*c, 255)) for v in range(min(y, old if old is not None else y), max(y, old if old is not None else y) + 1)]; old = y
    [q.putpixel((x, 17), (*(150, 130, 60), 255)) for x in range(2, 9 if k < 4 else 3)]
    [b.rod((17, 11, 3), (x, y, 2), 1.1, "steel") for x, y in ((4, 6), (30, 6), (5, 17), (29, 17))]; [b.ball(x, y, 1.5, 1.6, 1.6, 1.6, "rubber") for x, y in ((4, 6), (30, 6), (5, 17), (29, 17))]
    b.rod((17, 11, 2), (17, 11, 36), 1.7, "steel").box(5, 29, 5, 18, 20, 22.5, "paint", .8).rod((5, 18, 24), (29, 18, 24), .6, "steel").box(2, 32, 4, 18, 34, 61, "cream", 2.2).box(3.5, 30.5, 17, 19.5, 36.5, 59, "dark", 1).sign(5, 29, 40, 57.5, q, 17, True)
    [b.ball(x, 19.3, 38.3, .9, .9, .9, "amber" if x > 20 else "steel") for x in (7, 11, 15, 25)]; return b.rod((10, 15, 22), (4, 18, 9), .5, "rubber").rod((4, 18, 9), (8, 18, 23), .5, "rubber")
def curtain(font):
    b = Thing(6, 78, 60, 7); b.rod((3, 1, 58), (3, 77, 58), .9, "steel"); [b.rod((3 + 1.1 * (i % 2 * 2 - 1), 2 + 3.9 * i, 8 + .7 * (i * 7 % 3)), (3 + .7 * (i % 2 * 2 - 1), 2 + 3.9 * i, 57), 2.1, "curtain", 1.3) for i in range(20)]; return b.blood(3, 76, 26, 5, 12, 2)
def locker(font, k=0):
    b = Thing(36, 24, 78, 11 + k); b.box(0, 36, 0, 3, 1, 78, "dark", .4).box(0, 1.6, 0, 23, 1, 78, "green", .5).box(34.4, 36, 0, 23, 1, 78, "green", .5).box(0, 36, 0, 23, 75.5, 78, "green", .6).box(0, 36, 0, 23, 0, 4, "green", .5)
    def door(x0, x1, y0, y1): b.box(x0, x1, y0, y1, 4.5, 75, "green", .7); [b.box(x0 + 3, x1 - 3, y1 - .2, y1 + .5, z, z + 1.1, "tar", .2) for z in (60, 63, 66, 69)]; b.box(x0 + 3.5, x1 - 3.5, y1 - .2, y1 + .4, 53, 57, "paper", .2)
    if k == 0: door(1.8, 17.6, 21, 23.2); door(18.4, 34.2, 21, 23.2); [b.box(x, x + 1.6, 23, 24, 33, 41, "steel", .5) for x in (14, 20.4)]; b.ball(20.9, 24, 31.5, 1.7, 1, 2, "brass")
    else:
        b.box(1.6, 34.4, 3, 21, 62, 63.5, "green", .4).box(4, 13, 6, 17, 63.5, 70, "wood", 1).soft(18, 30, 6, 16, 63.5, 68, "blanket", 2, 1.5)
        if k == 1: b.rod((3, 10, 58), (33, 10, 58), .7, "steel").soft(7, 19, 7, 15, 22, 56, "leather", 3, 3, 7).soft(20, 29, 8, 14, 28, 56, "sheet", 2.5, 3, 6).rod((13, 10, 55), (13, 10, 59), .5, "steel").box(8, 14, 8, 19, 4, 8, "oak", 1.5).box(16, 22, 9, 20, 4, 8, "oak", 1.5).rod((31, 13, 5), (31, 9, 52), 1.1, "dark")
        b.box(33.6, 35.6, 21, 24, 4.5, 75, "green", .6)
    return b
def bench(font): b = Thing(90, 20, 18, 13); [b.rod((x, 4, 1), (x, 4, 13), 1.3, "steel").rod((x, 16, 1), (x, 16, 13), 1.3, "steel").rod((x, 4, 12), (x, 16, 12), 1, "steel") for x in (9, 81)]; [b.box(0, 90, 2 + 6 * i, 7.4 + 6 * i, 13.5, 17, "wood", 1) for i in range(3)]; return b
def cart(font):
    b = Thing(40, 24, 42, 17); [b.rod((x, y, 3), (x, y, 38), 1, "steel") for x in (2, 38) for y in (3, 21)]; [b.ball(x, y, 1.6, 1.6, 1.3, 1.6, "rubber") for x in (2, 38) for y in (3, 21)]; [b.box(1, 39, 2, 22, z, z + 1.3, "steel", .4) for z in (10, 35)]
    [b.rod((2, y, z), (38, y, z), .6, "steel") for y, z in ((3, 38.5), (21.3, 38.5))]; b.soft(8, 31, 5, 17, 11.3, 17, "sheet", 2, 2).soft(9, 29, 6, 17, 16, 21, "blanket", 2, 2); b.drum(9, 9, 36.3, 42, 2.6, "china").drum(15, 7, 36.3, 43, 1.7, "amber").box(18, 35, 9, 17, 36.3, 37.6, "steel", .5)
    [b.rod((20 + 3 * i, 10.5, 38), (21 + 3 * i, 16, 38), .5, "steel") for i in range(5)]; return b.blood(29, 13, 37.5, 2.5, 0, 2).blood(13, 15, 36, 2, 0, 5)
def chairs(font):
    b = Thing(112, 26, 38, 19); b.rod((4, 15, 10), (108, 15, 10), 1.4, "steel"); [b.rod((x, 15, 10), (x, 6, 1), 1.2, "steel").rod((x, 15, 10), (x, 24, 1), 1.2, "steel") for x in (12, 56, 100)]
    for i in range(4):
        x = 2 + 28 * i; b.soft(x + .5, x + 23.5, 7, 25, 13, 17, "teal", 2.2, .9, 8).soft(x + .5, x + 23.5, 2.5, 7, 15, 37, "teal", 2.4, .9, 8)
        if i == 2 and WEAR[0]: b.soft(x + 7, x + 15, 11, 18, 17, 19, "dry", 1, 1.5, 4)                                               # The stuffing comes out
    b.blood(40, 17, 17.5, 4.5, 0, 9); return b.sign(88, 104, 20, 32, _taped(), 4) if WEAR[0] else b
def _taped(): q = Image.new("RGBA", (16, 12)); [q.paste((150, 142, 112, 255), (i, i * 3 // 4, i + 3, i * 3 // 4 + 2)) for i in range(14)]; [q.paste((150, 142, 112, 255), (13 - i, i * 3 // 4, 16 - i, i * 3 // 4 + 2)) for i in range(14)]; return q
def sofa(font):
    b = Thing(96, 40, 36, 23); b.box(3, 93, 5, 36, 2, 9, "oak", 1); [b.box(x, x + 4, y, y + 4, 0, 4, "oak", .8) for x in (5, 87) for y in (6, 32)]; b.soft(2, 94, 2, 13, 5, 35, "leather", 5, 1.6, 12)
    b.soft(0, 13, 4, 39, 4, 25, "leather", 5, 1.4, 12).soft(83, 96, 4, 39, 4, 25, "leather", 5, 1.4, 12); b.soft(12, 48.2, 11, 38, 8, 19, "leather", 3.5, 2, 13).soft(47.8, 84, 11, 38, 8, 19, "leather", 3.5, 2.6, 13)
    for x in (30, 66): b.ball(x, 13.3, 27, 1, .7, 1, "oak")
    b.soft(60, 75, 12, 20, 17, 30, "blanket", 4, 2, 7); WEAR[0] and b.soft(23, 30, 24, 31, 17.5, 20.3, "dry", 1, 2, 4); return b.blood(38, 27, 19, 4, 0, 6)
def coffee(font):
    b = Thing(60, 34, 22, 29); [b.rod((x, y, 0), (x, y, 16), 1.9, "oak", 1.5) for x in (4, 56) for y in (4, 30)]; b.box(0, 60, 0, 34, 16, 19.5, "wood", 1.2).box(3, 57, 2, 32, 7, 8.2, "oak", .5).drum(15, 12, 19.5, 23, 2.6, "china").ball(15, 12, 23, 1.8, 1.8, .5, "earth"); b.box(32, 44, 9, 20, 19.5, 20.3, "paper", .3).box(36, 50, 14, 25, 20, 20.9, "paper", .3).box(10, 24, 21, 28, 19.5, 21, "red", .4); return b
def plant(font):
    """Nobody has watered it since."""
    b = Thing(40, 28, 70, 31); b.drum(20, 15, 0, 17, 7, "clay", 9.5, 1, .8).drum(20, 15, 15, 18.5, 10.3, "clay", 10.3, 1, .8).ball(20, 15, 18, 9, 7, 1.5, "earth", 1, 3); g = np.random.default_rng(5)
    b.rod((20, 15, 17), (21, 14, 40), 1.3, "oak", 1).rod((21, 14, 38), (18, 13, 58), 1, "oak", .6).rod((20.5, 14, 30), (29, 16, 46), .8, "oak", .5).rod((20.5, 14, 33), (11, 16, 47), .8, "oak", .5)
    for i in range(38):
        x, y, z = [(19, 13, 56), (29, 16, 46), (11, 16, 47), (20, 14, 44), (18, 13, 62)][i % 5]; a = g.uniform(0, 6.28); L = g.uniform(5, 10); u = L * math.cos(a); up = g.uniform(-.2, .7) * L; m = "dry" if g.random() < .42 * WEAR[0] else "leaf"
        m_ = (x + .6 * u, y + .35 * L * math.sin(a), z + up); tip = (min(38, max(2, x + u)), y + .6 * L * math.sin(a) + 1, z + up - g.uniform(2, 7 if m == "leaf" else 11)); b.rod((x, y, z), m_, .5, m, 1.5).rod(m_, tip, 1.5, m, .2)
    WEAR[0] and [b.ball(x, y, .6, 1.9, 1.3, .6, "dry") for x, y in ((7, 20), (31, 24), (34, 15), (12, 25))]; return b
def machine(font):
    b = Thing(50, 24, 72, 37); b.box(0, 50, 0, 22, 1, 72, "red", 1.4).box(2, 48, 2, 21, 0, 3, "dark", .4).box(2.5, 35, 21, 23.2, 17.5, 58.5, "dark", .8).box(4.5, 33, 21.5, 23.3, 19.5, 56.5, "tar", .2).box(37, 47.5, 21, 22.9, 18, 58, "red", .6)
    for r, z in enumerate((45, 33, 21)):
        b.box(4.5, 33, 22.6, 23.6, z - 1.4, z - .3, "steel", .2)
        for i in range(4):
            if (r, i) not in ((0, 2), (1, 1), (2, 3), (2, 0)): b.drum(8 + 7.2 * i, 22.4, z, z + 8.5, 2.3, ("china", "green", "amber", "bag")[i], 1.9, .5, .7).drum(8 + 7.2 * i, 22.4, z + 8, z + 10, 1.3, "white", 1.3, .3, .7)
    b.box(6, 32, 21, 23.3, 5, 14, "tar", .8).box(6, 32, 22.6, 23.9, 11.5, 14, "steel", .5); q = Image.new("RGBA", (8, 5), (20, 34, 18, 255)); [q.putpixel(v, (104, 190, 72, 255)) for v in ((1, 1), (1, 2), (1, 3), (3, 1), (3, 3), (5, 1), (5, 2), (6, 3))]
    b.sign(38.5, 46, 47, 53, q, 20, True); [b.ball(40 + 2.4 * i, 23, 42 - 3 * j, .9, .7, .9, "steel") for i in range(3) for j in range(3)]; b.box(40.5, 44.5, 22.4, 23.4, 28, 30, "tar", .2)
    words(b, 6, 69.5, "LYSSA", (172, 156, 122), font); c = Image.new("RGBA", (28, 36)); pts = [(3, 2), (8, 9), (13, 13), (19, 24), (26, 33)]; d = ImageDraw.Draw(c); d.line(pts, (128, 140, 138, 255)); d.line([(13, 13), (22, 9), (27, 3)], (110, 122, 120, 255)); d.line([(13, 13), (6, 21), (2, 31)], (110, 122, 120, 255)); WEAR[0] and b.sign(5, 33, 20, 56, c, 22)
    return b.blood(41, 23, 24, 3.5, 12, 7)
def desk(font, t="RECEPTION"):
    b = Thing(230, 40, 40, 41 + len(t)); b.box(1, 229, 8, 38, 0, 34, "cream", .8).box(0, 230, 4, 40, 34, 37.5, "wood", 1.3); [b.box(x, x + 1, 37.5, 38.4, 3, 33, "dark", .3) for x in (57, 115, 172)]; b.box(1, 229, 37.5, 39, 0, 4, "dark", .6).box(1, 229, 37.4, 38.7, 8.5, 12.5, "teal", .4)
    words(b, 115 - 4 * len(t), 30, t, (34, 62, 64), font, 2, 36, .3); b.box(30, 54, 12, 24, 37.5, 39.3, "dark", .6); [b.box(32 + 3.3 * i, 34.5 + 3.3 * i, 13.5 + 3 * j, 15.8 + 3 * j, 39, 40, "cream", .3) for i in range(6) for j in range(3)]
    b.box(150, 166, 12, 24, 37.5, 38.2, "paper", .2).box(154, 171, 15, 28, 38, 38.9, "paper", .2).box(70, 84, 10, 20, 37.5, 41, "dark", 1.5).rod((71, 15, 42), (83, 15, 42), 1.3, "dark").rod((206, 20, 38), (206, 20, 41), 4.5, "brass", 1); return b.blood(140, 37, 34, 7, 20, 3).blood(129, 24, 37, 5, 0, 4)
def screen(font):
    b = Thing(34, 12, 34, 43); q = Image.new("RGBA", (28, 20), (16, 30, 44, 255)); [q.paste((70, 120, 138, 255), (2, y, x, y + 1)) for y, x in ((3, 15), (6, 23), (9, 19), (12, 8))]; q.paste((150, 150, 120, 255), (2, 15, 6, 17)); b.box(11, 23, 3, 11, 0, 2, "dark", .8).rod((17, 6, 1), (17, 6, 8), 2.2, "dark").box(0, 34, 2, 10, 6, 33, "cream", 2).box(2.5, 31.5, 9, 11, 8.5, 30.5, "dark", .8); return b.sign(4, 30, 10.5, 29, q, 9, True)
def table(font, k=0):
    """k: 0 nobody, 1 somebody asleep under a sheet, 2 somebody opened, 3 somebody who left an arm hanging."""
    b = Thing(56, 96, 34, 47 + k); b.box(17, 39, 34, 62, 0, 3, "dark", 1).drum(28, 48, 3, 20, 6, "steel", 5); b.box(3, 53, 2, 94, 20, 23.5, "steel", 1).soft(6, 50, 4, 92, 23.5, 28, "teal", 2, .8).soft(13, 43, 6, 19, 27, 31.5, "sheet", 2.5, 1.6, 7)
    def strap(y, z=27.5): b.box(1, 55, y, y + 3.4, z, z + 2.3, "leather", .8).box(24, 30, y - .6, y + 4, z + 1.5, z + 3.1, "brass", .4)
    if k == 0: b.soft(4, 52, 52, 88, 24, 29, "sheet", 2, 2.2, 8); strap(34); strap(66); return b.blood(28, 46, 28, 11, 0, 6).blood(17, 74, 29, 6, 0, 7).blood(38, 93, 27, 5, 10, 2)
    # Head, neck, trunk and arms in one; the rest is under a sheet
    n = len(b.p); b.ball(28, 14.5, 32.2, 4.9, 6.3, 4.6, "skin").rod((28, 19, 30.5), (28, 25, 29.5), 2.1, "skin").ball(28, 31, 28.6, 10, 6.5, 4.2, "skin").ball(28, 40, 28.3, 8, 10, 4, "skin").ball(28, 50, 28.3, 8, 6, 4, "skin")
    for v in (-1, 1):
        b.ball(28 + 10.5 * v, 28.3, 28.6, 2.6, 2.8, 2.5, "skin")
        if v == 1 and k == 3: b.rod((39, 29, 28.8), (49, 36, 29), 2.1, "skin", 1.7).rod((49, 36, 29), (53.6, 40, 17), 1.6, "skin", 1.1).ball(53.8, 40.4, 14, 1.2, .9, 2.2, "skin")
        else: b.rod((28 + 12 * v, 29, 28.6), (28 + 15.5 * v, 42, 28.4), 2.1, "skin", 1.7).rod((28 + 15.5 * v, 42, 28.4), (28 + 14.5 * v, 54, 28.6), 1.6, "skin", 1.1).ball(28 + 14.3 * v, 57, 28.6, 1.3, 2.4, .9, "skin")
    b.melt(len(b.p) - n, .9)
    b.ball(28, 10.4, 32.7, 5.9, 4.6, 5, ("oak", "oak", "dark", "dry")[k], 1.4, 2.5).ball(28, 16.2, 36.6, .8, 1.5, .9, "skin"); [b.box(28 + v - 1.1, 28 + v + 1.1, 14, 14.8, 35.9, 36.9, "tar", .3) for v in (-2.1, 2.1)]; b.box(26.6, 29.4, 18.4, 19, 35.2, 36.2, "gore", .2)
    top = {1: 29, 2: 51, 3: 44}[k]; n = len(b.p)
    b.box(4.5, 51.5, top + 1, 87, 24.5, 28.6, "sheet", 1.6).ball(28, top + 8, 28, 12, 8, 4.6, "sheet").ball(28, 53, 28, 10.5, 9, 5.4, "sheet").rod((23.5, 55, 28.6), (22.6, 82, 28.4), 4, "sheet", 2.6).rod((32.5, 55, 28.6), (33.4, 82, 28.4), 4, "sheet", 2.6).ball(22.4, 84.5, 31, 2.6, 2.4, 3.6, "sheet").ball(33.6, 84.5, 31, 2.6, 2.4, 3.6, "sheet")
    if k == 1: b.ball(28, 43, 29.6, 10.8, 12, 4.8, "sheet")
    b.melt(len(b.p) - n, 1.5).soft(4.5, 51.5, top - 1.5, top + 4.5, 26.5, 31.4 if k != 1 else 33, "sheet", 2, 1.5, 6); strap(66, 31.6)
    if k == 1: b.rod((28, 18, 38), (14, 10, 34), .7, "bag").rod((14, 10, 34), (5, 6, 26), .7, "bag").ball(28, 17.8, 36.4, 2.7, 2.6, 1.7, "bag")
    if k == 2:
        q = np.linspace(0, 1, 6); b.ball(28, 39, 32.6, 4.2, 8.6, 1.9, "gore", .6, 3).ball(27, 37, 33.8, 2, 3, 1.2, "gore", .8, 2).ball(29.3, 42, 33.8, 1.9, 2.6, 1.1, "gore", .8, 2); [b.rod((23.5, y, 33.6), (20, y, 34.4), .5, "steel").rod((32.5, y, 33.6), (36, y, 34.4), .5, "steel") for y in (34, 39, 44)]
        b.rod((40, 50, 30.6), (46, 46, 30.6), .6, "steel").blood(28, 52, 31, 6, 0, 6).blood(45, 60, 29, 3, 0, 2).blood(38, 93, 27, 4, 10, 2)
    if k == 3: b.blood(28, 46, 33, 6, 0, 7).blood(54, 41, 15, 1.6, 0, 3)
    return b
def drawers(font):
    b = Thing(120, 26, 74, 53); b.box(0, 120, 0, 23, 0, 74, "steel", 1)
    for i in range(3):
        for j in range(2):
            x, z = 3.5 + 39 * i, 4 + 35 * j
            if (i, j) == (1, 0): b.box(x, x + 35, 22, 23.3, z, z + 31, "tar", .4).box(x + 1, x + 34, 20, 25, z + 2, z + 5.5, "steel", .6).soft(x + 3, x + 32, 18, 25, z + 5, z + 10, "sheet", 2.5, 2, 6).ball(x + 12, 24, z + 10, 2.3, 2, 3.4, "skin", .5, 3).ball(x + 19, 24, z + 9.6, 2.3, 2, 3.2, "skin", .5, 3); b.box(x + 19.5, x + 24, 25, 25.8, z + 5, z + 9, "paper", .2)
            else: b.box(x, x + 35, 22, 24.4, z, z + 31, "steel", 1.2).box(x + 11, x + 24, 24, 25.8, z + 13, z + 16, "dark", .7).box(x + 12, x + 23, 24, 24.8, z + 20, z + 25, "paper", .2); [b.box(x + 1, x + 2.6, 24, 25.3, v, v + 3.5, "dark", .4) for v in (z + 5, z + 22)]
    return b.blood(44, 24, 30, 4, 16, 3)
def toilet(font, mat="white"):
    b = Thing(28, 36, 46, 59 + (mat != "white")); m = "brass" if mat != "white" else "china"; b.box(3, 25, 0, 8, 17, 37, m, 2).box(2, 26, 0, 9, 36, 39, m, 1.2).rod((6, 9, 33), (10, 9.6, 33), .7, "steel").drum(14, 20, 0, 12, 6, m, 7.5, 1.5, 1.2).ball(14, 21, 13, 11, 14, 7.5, m)
    b.p.pop(); b.ball(14, 21, 9, 9.5, 12, 7, m).tube(14, 21.5, 9, 18.5, 9.6, m, 1.9, 1.2, 1.4).drum(14, 21.5, 9, 13.5, 8.6, "slime" if mat == "white" else "amber", 8.6, .3, 1.2); return b.blood(20, 30, 17, 2.6, 8, 2)
def stall(font): return Thing(6, 62, 36, 61).box(1.5, 4.5, 1, 61, 6, 34, "green", .7).box(1, 5, 59, 62, 0, 36, "steel", .8).box(1, 5, 0, 3, 0, 36, "steel", .8)
def sinks(font):
    b = Thing(96, 30, 72, 67); q = Image.new("RGBA", (86, 32)); a = np.zeros((32, 86, 4), np.uint8); Y, X = np.mgrid[:32, :86]; v = 40 + 26 * (((X - Y) % 41) < 9) + 12 * (((X - Y) % 41) < 3); a[..., 0], a[..., 1], a[..., 2], a[..., 3] = v, v + 12, v + 16, 255; q = Image.fromarray(a, "RGBA"); d = ImageDraw.Draw(q)
    for e in ((70, 0), (85, 9), (80, 31), (49, 31), (43, 17), (50, 3)) if WEAR[0] else (): d.line([(60, 14), ((60 + e[0]) // 2 + 2, (14 + e[1]) // 2 - 1), e], (128, 140, 138, 255))
    b.box(0, 96, 0, 2, 0, 71, "cream", .6).box(3, 93, 1, 4, 33, 67, "steel", .8).sign(5, 91, 35, 65.5, q, 3).box(2, 94, 3, 29, 17, 23.5, "china", 2); [b.rod((x, 24, 0), (x, 24, 17), 1.2, "steel") for x in (7, 89)]
    for x in (25, 71): b.drum(x, 17.5, 22.5, 24, 14.5, "china", 14.5, .5, .62).drum(x, 17.5, 22.8, 24.3, 12.4, "blanket", 12.4, .3, .62).drum(x, 18, 23, 24.45, 1.5, "tar", 1.5, .2, .7).rod((x, 5, 24), (x, 5, 30), 1.1, "steel").rod((x, 5, 30), (x, 11, 29), 1, "steel"); [b.ball(x + v, 5.5, 25.5, 1.4, 1.4, 1.4, "brass") for v in (-6, 6)]
    return b.blood(24, 19, 24, 7, 0, 5).blood(29, 29, 22, 4, 12, 3)
def shelf(font, k=0):
    """What is left on it. Somebody was here before you."""
    b = Thing(96, 22, 74, 71 + k); g = np.random.default_rng(100 + k); b.box(0, 96, 0, 1.5, 1, 74, "dark", .3)
    for x in (0, 94): [b.box(x, x + 2, y, y + 2, 0, 74, "steel", .5) for y in (0, 20)]
    for z in (3, 20, 37, 54): b.box(1, 95, 1, 22, z, z + 1.6, "steel", .4).box(1, 95, 20.8, 22, z - .8, z + 2.3, "paint", .4)
    b.box(0, 96, 0, 22, 72.3, 74, "steel", .5)
    for z in (4.6, 21.6, 38.6, 55.6):
        x = 4 + g.uniform(0, 5)
        while x < 86:
            t = g.integers(0, 9); w = 7
            if t == 0: w = g.uniform(11, 17); w = min(w, 92 - x); h = g.uniform(7, 12); y = g.uniform(4, 7); b.box(x, x + w, y, 18, z, z + h, "card", .5).box(x + w * .42, x + w * .58, y, 18.3, z, z + h + .3, "paper", .2)
            elif t in (1, 2): w = 6.4; h = g.uniform(7, 10); m = ("amber", "amber", "white", "bag")[g.integers(4)]; b.drum(x + 3, 14, z, z + h, 2.9, m, 2.9, .7).drum(x + 3, 14, z + h, z + h + 2.2, 2.3, "white" if m != "white" else "red", 2.3, .4); m != "white" and b.drum(x + 3, 14, z + 1.8, z + h - 2, 3.05, "paper", 3.05, .2)
            elif t == 3: w = 9; h = g.uniform(8, 11); m = ("slime", "glass", "slime")[g.integers(3)]; b.drum(x + 4, 13, z, z + h, 4, m, 4, 1).drum(x + 4, 13, z + h, z + h + 1.6, 3.7, "steel", 3.7, .4).ball(x + 4, 16.4, z + h * .48, 2.1, 1.2, 2.3, "skin", .8, 3)
            elif t == 4:
                w = 12
                for i in range(int(g.integers(2, 4))): b.box(x + g.uniform(0, 1), x + 10.5, 5, 17 + g.uniform(0, 1.5), z + 3 * i, z + 3 * i + 2.8, ("white", "teal", "red", "white", "yellow")[g.integers(5)], .3)
            elif t == 5: w = 13; b.soft(x, x + 12, 5, 19, z, z + g.uniform(5, 9), ("sheet", "blanket")[g.integers(2)], 2, 2, 5)
            elif t == 6: w = 10; b.rod((x + 2, 15, z + 2.6), (x + 9, 17, z + 2.6), 2.5, "amber").rod((x + 1, 14.8, z + 2.6), (x + 1.6, 14.9, z + 2.6), 2.2, "white")       # Fallen over
            elif t == 7: w = 6
            else: w = g.uniform(8, 15)
            x += w + g.uniform(.6, 2)
    if k % 3 == 0: b.blood(70 - 5 * k, 22, 39, 3, 14, k)
    return b
def crib(font, k=0):
    """Made up, and nobody in it. Pills on strings go round above it: k is how far, 0 to 7 of a third of a turn."""
    b = Thing(38, 50, 76, 83); [b.rod((x, y, 1), (x, y, 30), 1.3, "white").ball(x, y, 31, 1.7, 1.7, 1.7, "brass").ball(x, y, 1.4, 1.5, 1.5, 1.4, "rubber") for x in (1.8, 36.2) for y in (1.8, 48.2)]
    for z, r in ((28.5, 1.1), (11, .9)): [b.rod((1.8, y, z), (36.2, y, z), r, "white") for y in (1.8, 48.2)]; [b.rod((x, 1.8, z), (x, 48.2, z), r, "white") for x in (1.8, 36.2)]
    [b.rod((x, y, 11), (x, y, 28.5), .55, "white") for x in np.linspace(6.7, 31.3, 6) for y in (1.8, 48.2)]; [b.rod((x, y, 11), (x, y, 28.5), .55, "white") for y in np.linspace(8, 42, 7) for x in (1.8, 36.2)]
    b.soft(3.4, 34.6, 3.4, 46.6, 9, 14, "sheet", 2, .8).soft(9, 29, 5.5, 16, 13, 17, "sheet", 2.2, 1.4, 6).soft(3.2, 34.8, 23, 46.8, 10, 15.8, "teal", 2, 1).soft(3, 35, 21.5, 26.5, 11, 16.6, "sheet", 1.6, 1)
    b.rod((19, 1.8, 28), (19, 1.8, 73), 1, "white").rod((19, 1.8, 73), (19, 19, 74), .9, "white").ball(19, 19, 72.6, 2, 2, 1.7, "brass")
    for n, m in enumerate(("red", "teal", "yellow")):
        a = 2 * math.pi * (n + k / 8) / 3; c, d = math.cos(a), math.sin(a); x, y, z = 19 + 13 * c, 19 + 13 * d, 58 - 3 * n; b.rod((19, 19, 72), (x, y, 71.5), .7, "white").rod((x, y, z), (x, y, 71), .32, "paper").rod((x, y, z - 2.6), (x, y, z - 4), 2.3, m).rod((x, y, z - 4.2), (x, y, z - 6.4), 2.25, "white")
    return b
def pot(font):
    """The soup of the day."""
    b = Thing(64, 50, 50, 89); [b.rod((32 + 21 * c, 25 + 15 * d, 0), (32 + 20 * c, 25 + 14 * d, 9), 2.2, "dark") for c, d in ((-1, -1), (1, -1), (-1, 1), (1, 1))]
    b.drum(32, 25, 5, 20, 26, "steel", 29.4, 3, .78).tube(32, 25, 16, 38, 28.4, "steel", 1, .78).tube(32, 25, 36.5, 39.4, 29, "steel", 1.6, .78, 1.2).tube(32, 25, 13, 15, 28.3, "dark", 1, .78).drum(32, 25, 16, 33.5, 27.6, "soup", 27.6, .4, .78)
    for x, s in ((1.6, 1), (62.4, -1)): b.rod((x, 20, 30), (x, 31, 30), 1.4, "dark").rod((x, 20, 30), (x + 3 * s, 20, 30), 1.4, "dark").rod((x, 31, 30), (x + 3 * s, 31, 30), 1.4, "dark")
    g = np.random.default_rng(8); [b.ball(32 + 22 * math.cos(a) * q, 25 + 16 * math.sin(a) * q, 33.3, r, r, r * .5, "soup") for a, q, r in zip(g.uniform(0, 6.28, 17), g.uniform(.3, 1, 17), g.uniform(.8, 2.4, 17))]
    g = np.random.default_rng(3); [b.ball(32 + 21 * math.cos(t) * q, 25 + 15 * math.sin(t) * q, 33.4, 1.7, 1.5, 1, c, .4) for t, q, c in zip(g.uniform(0, 6.28, 16), g.uniform(.2, 1, 16), ("orange", "card", "leaf", "white") * 4)]
    b.rod((27, 30, 33), (42, 8, 48), 1, "steel").ball(26, 31, 33.6, 4.2, 3.4, 1.8, "steel").ball(26, 31, 34.5, 3.2, 2.5, 1.2, "dark"); return b
def bodyparts(font):
    """A vat with what is left of several people. For the labs, not for the hospital."""
    b = Thing(64, 50, 50, 89); [b.rod((32 + 21 * c, 25 + 15 * d, 0), (32 + 20 * c, 25 + 14 * d, 9), 2.2, "dark") for c, d in ((-1, -1), (1, -1), (-1, 1), (1, 1))]
    b.drum(32, 25, 5, 20, 26, "steel", 29.4, 3, .78).tube(32, 25, 16, 38, 28.4, "steel", 1, .78).tube(32, 25, 36.5, 39.4, 29, "steel", 1.6, .78, 1.2).tube(32, 25, 13, 15, 28.3, "dark", 1, .78).drum(32, 25, 16, 33.5, 27.6, "slime", 27.6, .4, .78)
    for x, s in ((1.6, 1), (62.4, -1)): b.rod((x, 20, 30), (x, 31, 30), 1.4, "dark").rod((x, 20, 30), (x + 3 * s, 20, 30), 1.4, "dark").rod((x, 31, 30), (x + 3 * s, 31, 30), 1.4, "dark")
    g = np.random.default_rng(8); [b.ball(32 + 22 * math.cos(a) * q, 25 + 16 * math.sin(a) * q, 33.3, r, r, r * .7, "slime") for a, q, r in zip(g.uniform(0, 6.28, 17), g.uniform(.3, 1, 17), g.uniform(.8, 2.4, 17))]
    b.rod((18, 20, 32), (19, 20, 41), 2.3, "slimy", 2).box(15.6, 22.6, 18.6, 21.6, 40, 45, "slimy", 1.4); [b.rod((16.5 + 1.8 * i, 20, 44), (15.6 + 2.5 * i, 20.6, 48.8 - .8 * abs(i - 1.4)), .95, "slimy", .75) for i in range(4)]; b.rod((22, 20, 41), (25.4, 20.6, 43.8), 1, "slimy", .8)      # A hand
    b.box(37.5, 46.5, 26, 33.5, 31, 45, "dark", 2.6).tube(42, 29.7, 43, 46.4, 4.2, "leather", 1, .85).drum(42, 29.7, 43, 45, 3.6, "tar", 3.6, .3, .85).box(38, 55, 28.5, 35.5, 31, 36.5, "dark", 2.4).box(37.5, 55.6, 28.2, 36, 31, 33.3, "rubber", .8); [b.rod((39.6, 33.9, z), (44.4, 33.9, z + 1.2), .45, "paper") for z in (37.5, 39.8, 42)]      # A boot
    b.rod((31, 32, 33), (40, 10, 47), 1.3, "wood", 1.1).ball(27, 14, 33.6, 3.4, 2.6, 2, "white", .3).ball(27.3, 16.3, 34, 1.3, .8, 1.2, "tar").rod((9.5, 29, 33.6), (15, 33, 33.8), 1, "skin").ball(15.6, 33.6, 34, 1.5, 1.3, 1.2, "skin")           # An eye, a bone
    for x, z in ((15, 37), (45, 36)): b.blots.append((np.array([x, 25 + 23 * math.sqrt(max(0, 1 - ((x - 32) / 30) ** 2)), z], F), 3.2, 14, int(x)))
    return b
def xray(font):
    """The X-ray: a table, and what looks at whoever is near it."""
    b = Thing(76, 60, 84, 97); [b.box(x, x + 4, y, y + 4, 0, 21, "dark", .8) for x in (8, 64) for y in (26, 50)]; b.box(12, 64, 27, 30, 6, 8, "dark", .5); b.box(4, 72, 22, 57, 20, 25.5, "cream", 1.3).box(5, 71, 56.3, 57.6, 21, 24.5, "steel", .4).soft(7, 69, 24.5, 54.5, 25, 29.5, "teal", 2, .7).soft(9, 22, 28, 50, 28.6, 32.5, "sheet", 2, 1.6, 7)
    [b.box(x, x + 3.4, 23, 56.5, 28.6, 30.4, "leather", .6) for x in (33, 55)]
    b.box(30, 46, 1, 12, 0, 4, "dark", 1).box(33, 43, 2, 10, 2, 81, "cream", 1.2); [b.box(36.6, 39.4, 9.6, 10.6, z, z + 1, "tar", .2) for z in range(30, 74, 4)]; b.box(33.5, 42.5, 5, 38, 74.5, 80.5, "cream", 1.2).box(31, 45, 3, 13, 70, 82, "paint", 1.5)
    b.box(23, 53, 27, 48, 60, 76, "cream", 2.6).drum(38, 38, 52, 60, 7, "dark", 9.5, .8).tube(38, 38, 51, 53, 6.6, "steel", .8).box(20, 23.5, 33, 42, 64, 72, "dark", 1).box(52.5, 56, 33, 42, 64, 72, "dark", 1).rod((17.5, 40, 66), (17.5, 40, 71), 1, "steel").rod((58.5, 40, 66), (58.5, 40, 71), 1, "steel").rod((17.5, 40, 68), (22, 40, 68), .8, "steel").rod((54, 40, 68), (58.5, 40, 68), .8, "steel")
    q = Image.new("RGBA", (28, 14)); [q.putpixel((x, y), (150, 112, 30, 255) if (x + y) // 3 % 2 else (20, 19, 20, 255)) for x in range(28) for y in range(10, 14)]
    for r, t in enumerate(("..###..", ".#.#.#.", "###.###", "..###..", ".#####.", "##...##")): [q.putpixel((10 + x, 2 + r), (150, 112, 30, 255)) for x, c in enumerate(t) if c == "#"]                                       # Something like a trefoil
    b.sign(24, 52, 60.8, 74.8, q, 46, False, .3).ball(49, 48, 71, 1.5, .8, 1.5, "red").rod((34, 2.5, 73), (27, 9, 44), .7, "rubber").rod((27, 9, 44), (30, 16, 22), .7, "rubber"); return b.blood(47, 40, 29.5, 6, 0, 4).blood(52, 57, 25, 3.5, 12, 6)
def barrier(font):
    """Across stairs that go nowhere any more."""
    b = Thing(132, 14, 44, 101); [b.rod((x, 7, 1), (x, 7, 43), 1.7, "steel").box(x - 3, x + 3, 0, 14, 0, 2, "dark", .8) for x in (7, 125)]; b.box(0, 132, 6, 9.4, 21, 42, "yellow", .8).box(0, 132, 6.5, 9.4, 7, 15, "white", .7); q = Image.new("RGBA", (132, 8)); [q.putpixel((x, y), (126, 30, 24, 255)) for x in range(132) for y in range(8) if (x + y) // 9 % 2]
    b.sign(0, 132, 7, 15, q, 8, False, .55); words(b, 18, 36.5, "OUT OF ORDER", (22, 20, 20), font, 2, 8, .25); [b.ball(x, 9.5, z, 1, .5, 1, "steel") for x in (3.5, 128.5) for z in (24, 39)]; b.rod((118, 8, 43), (118, 8, 41), 2.5, "dark").ball(118, 8, 46 - 2.2, 2.8, 2.8, 1.9, "amber"); return b.blood(36, 9.4, 24, 4, 10, 8)
def _shrunk(k, size, paint):
    """A picture drawn k times as large."""
    q = Image.new("RGB", (size[0] * k, size[1] * k)); paint(ImageDraw.Draw(q), q); return q.filter(ImageFilter.GaussianBlur(k * .35)).resize(size, Image.LANCZOS).convert("RGBA")
def tank(font, k=0):
    """What a hospital keeps in a laboratory and a store: oxygen, chained up (k 0 and 2), and a refrigerator of blood (1 and 3)."""
    b = Thing(48, 24, 78, 109 + k)
    if k % 2 == 0:
        b.box(0, 48, 0, 2, 2, 60, "paint", .6).box(0, 48, 0, 23, 0, 3, "dark", .8); [b.rod((x, 2, 2), (x, 2, 62), 1.2, "steel") for x in (1.5, 46.5)]
        for i, (x, y, m, h) in enumerate(((8.5, 8, "green", 58), (24, 7, "white", 61), (39.5, 8, "green", 58), (16, 16, "white" if k else "green", 56), (32, 16, "green" if k else "lead", 59))):
            b.drum(x, y, 3, h, 6.6, m, 6.6, 2.5).ball(x, y, h - 1, 6.3, 6.3, 5.5, "white" if m == "green" else m).drum(x, y, h + 3, h + 6.5, 2, "brass", 1.7, .4).box(x - 3.4, x + 3.4, y - 1, y + 1, h + 6, h + 8, "brass", .7).ball(x + 4, y + 1, h + 7, 1.9, 1.3, 1.9, "steel")
            if y > 10: q = Image.new("RGBA", (13, 12), (168, 162, 142, 255)); q.paste((126, 30, 24, 255), (0, 0, 13, 3)); q.alpha_composite(letters("OXY", (40, 44, 48), font, 1), (1, 5)); b.sign(x - 6.5, x + 6.5, 29, 41, q, 17, False, .5)
        for z in (22, 47): b.rod((1.5, 3, z), (9, 22.4, z - 1), .6, "steel").rod((39, 22.4, z - 1), (46.5, 3, z), .6, "steel"); [b.ball(9 + 2.5 * i, 23.1 - .5 * (i % 2), z - 1 - 2.2 * math.sin(i / 12 * 3.14), 1.5, .7, .9, "steel") for i in range(13)]
        return b
    b.box(1, 47, 1, 21, 2, 78, "white", 1.6); [b.box(x, x + 5, 3, 20, 0, 3, "dark", .6) for x in (3, 40)]; b.box(2, 46, 20, 22.6, 13, 66, "white", 1.2); q = Image.new("RGBA", (76, 92)); d = ImageDraw.Draw(q); g = np.random.default_rng(k)
    for y in range(92): d.line([(0, y), (75, y)], fill=(58 - y // 4, 76 - y // 4, 84 - y // 4, 255))
    for r in range(4):
        y = 22 + 23 * r; d.rectangle((0, y, 75, y + 1), fill=(118, 128, 130, 255))
        for i in range(6):
            if g.random() < .78:
                x = 3 + 12 * i; t = int(g.integers(0, 3)); c = (104 + 14 * t, 14 + 4 * t, 16 + 3 * t); d.rounded_rectangle((x, y - 16, x + 9, y - 1), 3, fill=(*c, 255)); d.line([(x + 1, y - 14), (x + 1, y - 4)], fill=(170, 70, 62, 255)); d.rectangle((x + 2, y - 12, x + 7, y - 6), fill=(176, 168, 148, 255)); d.line([(x + 3, y - 10), (x + 6, y - 10)], fill=(90, 40, 36, 255)); d.line([(x + 4, y - 19), (x + 4, y - 16)], fill=(150, 130, 120, 255))
    d.polygon([(8, 0), (22, 0), (0, 40), (0, 14)], fill=(104, 122, 130, 255)) if k == 1 or not WEAR[0] else [d.line([(44, 50), e], fill=(150, 162, 164, 255)) for e in ((75, 30), (70, 91), (30, 91), (12, 62), (28, 22), (50, 0))]
    b.sign(5, 43, 16, 62, q.resize((38, 46), Image.LANCZOS), 21, True).box(43.5, 45, 22, 24, 30, 48, "steel", .6); words(b, 8, 75.5, "BLOOD", (126, 26, 22), font, 1, 20, .3); t = Image.new("RGBA", (12, 5), (18, 26, 22, 255)); t.alpha_composite(letters("OK" if k == 1 else "HOT", (186, 60, 40), font, 1)); b.sign(31, 43, 70, 75, t, 20, True)
    return b.blood(24, 22.6, 14, 3, 9, 5)
def vat(font, k=0):
    """Glass, green, and somebody in it. k: four of it breathing."""
    w = Thing(40, 16, 66, 107); u = (0, .6, 1, .6)[k]; s = "white"; w.ball(20, 8, 56.5 + u, 5.6, 5, 7, s, .6).rod((20, 8, 50 + u), (20, 8, 46 + u), 2, s).ball(20, 8, 40 + u, 7, 4.5, 11, s, .8).ball(20, 8, 30 + u, 5.8, 4, 10, s, .6)
    for v in (-1, 1): w.rod((20 + 7 * v, 8, 44 + u), (20 + 11 * v, 9, 33 + u), 2, s, 1.5).rod((20 + 11 * v, 9, 33 + u), (20 + (8 + u) * v, 12, 23 + u), 1.5, s, 1.2).rod((20 + 3.2 * v, 8, 26 + u), (20 + 4.5 * v, 11, 13 + u), 2.7, s, 2).rod((20 + 4.5 * v, 11, 13 + u), (20 + 3.5 * v, 8, 2 + u), 1.9, s, 1.2)
    w.rod((20, 12, 55 + u), (23, 14, 66), .8, "dark").ball(20, 12.3, 54.5 + u, 2.3, 1.6, 2, "dark"); v = w.draw(False); m = np.asarray(v.filter(ImageFilter.GaussianBlur(1.1))).astype(F); m[..., :3] *= 255 / np.maximum(m[..., 3:], 40); m[..., 3] = np.minimum(m[..., 3] * 1.15, 255); Y, X = np.mgrid[:84, :42]; g = rough(np.stack([X.ravel(), Y.ravel() + 5 * k, 0 * X.ravel()], 1).astype(F), 15, 2).reshape(84, 42); light = (.52 + .5 * (1 - Y / 84.)) * (.75 + .5 * g); c = light[..., None] * np.array((48, 92, 44), F); a = m[..., 3:] / 255; lum = m[..., :3].mean(2, keepdims=True) / 110; lum = np.clip(.34 + .5 * lum, 0, 1.05) * (.72 + .55 * g[..., None]); c = c * (1 - a * .74) + a * .74 * lum * np.array((104, 128, 84), F)
    for i in range(9):
        y, x = int(4 + (i * 23 + 80 - 20 * k) % 80) % 84, 4 + i * 17 % 34; c[y, x] = c[y, x] * .5 + np.array((120, 168, 104)) * .6; c[max(y - 1, 0), x] += 16
    q = Image.fromarray(np.dstack([c.clip(0, 255), np.full((84, 42), 255)]).astype(np.uint8), "RGBA"); b = Thing(48, 24, 78, 109); b.drum(24, 12, 0, 9, 23.5, "steel", 23.5, 1.2, .5).drum(24, 12, 9, 69, 21, "glass", 21, .5, .5).drum(24, 12, 68, 76, 23.5, "steel", 22.5, 1.5, .5).drum(24, 12, 75, 78, 9, "dark", 8, .8, .5).sign(3, 45, 9, 68.5, q, 5, True)
    b.tube(24, 12, 9, 10.5, 21.6, "dark", .8, .5).tube(24, 12, 67, 68.3, 21.6, "dark", .8, .5).box(18, 30, 23, 24, 2.5, 7, "brass", .3).rod((40, 10, 77), (46.5, 10, 70), 1.1, "rubber").rod((46.5, 10, 70), (46.5, 10, 4), 1.1, "rubber"); [b.ball(24 + 21 * v, 18, z, .9, .9, .9, "dark") for v in (-.8, .8) for z in (4.5, 72)]; return b
LOGO = {"crate": ((150, 142, 122), (112, 30, 26)), "crate2": ((34, 76, 74), (150, 142, 122))}
def pallet(font, k=0):
    """The makers' crates, stacked."""
    import charon_people as gp; b = Thing(54, 24, 40, 113 + k); who = ("crate", "crate2")[k]; name, _, _, rows = gp.MAKERS[who]; rows = rows.split(); c = (LOGO[who][1], (150, 120, 60)) if k == 0 else (LOGO[who][1], (160, 104, 30)); q = Image.new("RGBA", (22, 15)); o = (22 - len(rows[0])) // 2
    [q.putpixel((o + x, y), (*c[v == "+"], 255)) for y, r in enumerate(rows) for x, v in enumerate(r) if v in "#+"]; t = letters(name, c[0], font, 1); q.alpha_composite(t, ((23 - t.width) // 2, 10)); m = ("cream", "teal")[k]
    for x, y, z in ((1, 3, 3), (28, 2, 3), (14 + 3 * k, 2, 21)):
        b.box(x, x + 25, y, y + 19, z, z + 17.4, m, .9); [b.box(x - .3 + u, x + u + 1.9, y + 17.5, y + 19.6, z + .2, z + 17.2, "steel", .4) for u in (0, 23.4)]; b.box(x, x + 25, y + 8.5, y + 10.5, z + 16.5, z + 17.9, "paper", .2); b.signs.append((x + 2, x + 24, z + 1.2, z + 16.2, np.asarray(q).astype(F), y + 18.5, False, .35))
    b.box(0, 54, 2, 23, 1.6, 3, "wood", .4); [b.box(x, x + 4, 2, 23.5, 0, 2, "wood", .4) for x in (1, 25, 49)]; return b
def tv(font, k=0):
    """An old television on a small table: it goes through the makers' advertising, a warning and snow."""
    import charon_hospital as gh; old = np.asarray(gh.tv(k).draw()).astype(F)[15:55, 7:44, :3]; Y, X = np.mgrid[:40, :37]; r = (np.abs(X - 18) / 18.2) ** 5 + (np.abs(Y - 19.5) / 19.5) ** 5 < 1
    far = np.clip(1.06 - .42 * (((X - 18) / 19) ** 2 + ((Y - 19.5) / 20) ** 2), .2, 1) * np.where(Y % 2, .92, .74); c = old * far[..., None]; c = .86 * c + .07 * (np.roll(c, 1, 1) + np.roll(c, -1, 1)); c += 26 * np.exp(-((X - 9) ** 2 + (Y - 7) ** 2) / 14.)[..., None]; q = Image.fromarray(np.dstack([c.clip(0, 235), 255 * r]).astype(np.uint8), "RGBA")
    b = Thing(58, 24, 58, 127); [b.rod((x, y, 0), (x + (1 if x < 9 else -1), y, 10), 1.5, "oak", 1.8) for x in (6, 52) for y in (4, 21)]; b.box(2, 56, 1, 24, 9.5, 12.5, "wood", .9); b.box(3, 55, 2, 20, 12.5, 57, "wood", 2).box(4.5, 53.5, 18, 21.5, 14, 55.5, "dark", 1.2).box(44.5, 52, 21, 22.2, 15, 54.5, "steel", .5)
    b.sign(5.5, 42.5, 14.7, 54.7, q, 20, True); [b.ball(48.2, 22.5, z, 2.4, 1.2, 2.4, "dark").box(47.7, 48.8, 23, 24, z - 1.8, z + 1.8, "steel", .3) for z in (49, 41.5)]; [b.box(46, 50.6, 22, 22.7, z, z + .9, "tar", .2) for z in range(18, 34, 3)]
    return b
def film(font, k=0):
    """Two pictures on a lit screen: somebody's ribs, with a duck behind them; a hand with too many fingers."""
    def paint(d, q):
        W, H = q.size; z = 6; d.rectangle((0, 0, W, H), fill=(26, 52, 74)); bone, dim, hot = (176, 190, 190), (78, 110, 126), (196, 178, 96)
        if k == 0:
            d.ellipse((8 * z, 2 * z, 46 * z, 44 * z), fill=(42, 74, 96)); d.ellipse((12 * z, 5 * z, 26 * z, 36 * z), fill=(20, 40, 58)); d.ellipse((28 * z, 5 * z, 42 * z, 36 * z), fill=(20, 40, 58))
            for i in range(7):
                y = 3 + 4.9 * i; s = 11 + 5.5 * math.sin((i + 1) / 8 * 3.1)
                for v in (-1, 1): d.line([((27 + v * s * math.sin(t / 12 * 1.9)) * z, (y + 7.5 * (t / 12) ** 1.6) * z) for t in range(13)], fill=bone, width=int(1.5 * z), joint="curve")
            [d.rounded_rectangle((25 * z, (1 + 4.2 * i) * z, 29 * z, (4.4 + 4.2 * i) * z), z, fill=bone) for i in range(10)]; d.line([(7 * z, 5 * z), (26 * z, 2 * z)], fill=bone, width=2 * z); d.line([(47 * z, 5 * z), (28 * z, 2 * z)], fill=bone, width=2 * z)
            d.ellipse((31 * z, 23 * z, 44 * z, 31 * z), fill=hot); d.ellipse((39 * z, 17 * z, 46 * z, 24 * z), fill=hot); d.polygon([(45 * z, 20 * z), (50 * z, 21 * z), (45 * z, 23 * z)], fill=(214, 150, 70)); d.polygon([(31 * z, 26 * z), (29 * z, 21 * z), (36 * z, 24 * z)], fill=hot); d.ellipse((42 * z, 19 * z, 43.4 * z, 20.4 * z), fill=(26, 52, 74))
        else:
            d.polygon([(19 * z, 40 * z), (17 * z, 26 * z), (20 * z, 21 * z), (36 * z, 21 * z), (38 * z, 27 * z), (34 * z, 40 * z)], fill=(44, 78, 100))
            for i in range(7):
                a = -1.05 + 2.1 * i / 6; L = 23 - 1.1 * abs(i - 3) ** 1.5; x0, y0 = 27 + 9 * math.sin(a), 30 - 7 * math.cos(a) * 1.0; P = [(x0 + L * v * math.sin(a), y0 - L * v * math.cos(a)) for v in (0, .42, .46, .72, .76, 1)]; d.line([(x0 * z, y0 * z), (P[5][0] * z, P[5][1] * z)], fill=dim, width=int(4.2 * z)); d.line([((27 + 4 * math.sin(a)) * z, 35 * z), ((x0 - .6 * math.sin(a)) * z, (y0 + .6) * z)], fill=bone, width=int(1.7 * z)); [d.line([(P[j][0] * z, P[j][1] * z), (P[j + 1][0] * z, P[j + 1][1] * z)], fill=bone, width=int((1.9 - .25 * j / 2) * z)) for j in (0, 2, 4)]
            [d.ellipse((x * z, y * z, (x + 3.4) * z, (y + 3) * z), fill=bone) for x, y in ((21.5, 34), (25.2, 33.3), (29, 34), (23, 37.2), (27, 37))]
    q = _shrunk(6, (54, 36), paint); a = np.asarray(q).astype(F); Y, X = np.mgrid[:36, :54]; a[..., :3] *= (1.1 - .35 * (((X - 27) / 30.) ** 2 + ((Y - 18) / 21.) ** 2))[..., None]; q = Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA")
    b = Thing(58, 4, 50, 131 + k); b.box(0, 58, 0, 3, 10, 50, "steel", 1).sign(2, 56, 12, 47.5, q, 2, True).box(3, 55, 2, 4, 47.3, 49, "dark", .5); [b.box(x, x + 3, 3, 4, 45.5, 48.5, "steel", .3) for x in (12, 42)]; return b
MAKE = {f.__name__: f for f in (bed, drip, monitor, curtain, locker, bench, cart, chairs, sofa, coffee, plant, machine, desk, screen, table, drawers, toilet, stall, sinks, shelf, crib, pot, xray, barrier, tank, vat, bodyparts, pallet, tv, film)}
def name(n, *a): return "_".join([n, *map(str, a)]).replace(" ", "_").lower()
def one(job):
    at, n, a = job; import charon_people as gp; WEAR[0] = 0.0 if a[-1:] == ("clean",) else 1.0; MAKE[n](gp.FONT, *[v for v in a if v != "clean"]).draw().save(at, optimize=True); return at
def main():
    os.environ.update(HI="2", CHARON_GAME="1", OMP_NUM_THREADS="1"); here = os.path.dirname(os.path.abspath(__file__)) + "/pictures"; os.makedirs(here + "/labs", exist_ok=True); import charon_hospital as gh, charon_signs
    jobs = [(f"{here}/{name(n, *a)}.png", n, a) for n, a in dict.fromkeys([q[:2] for q in gh.FURNITURE] + [("drip", ()), ("screen", ()), ("bed", ("empty", "clean"))] + [("crib", (k,)) for k in range(8)])] + [(f"{here}/labs/{name(n, *a)}.png", n, a) for n, a in [("vat", (k,)) for k in range(4)] + [("bodyparts", ())]]
    with concurrent.futures.ProcessPoolExecutor(min(6, os.cpu_count())) as pool: print(len(list(pool.map(one, jobs))), "things")
    charon_signs.write(here)
if __name__ == "__main__": main()
