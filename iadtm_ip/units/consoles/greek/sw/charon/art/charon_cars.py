#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The vehicles of Greek's first game: charon_cars.py <out directory> draws them all on one sheet.

Each is a block of small cubes, x across it, y from its back to its front, z up, seen at the same slant
as the people of charon_people.py. The makers are those of its MAKERS. The ambulance has the staff of
Asclepius, not the red cross or the Star of Life, which are protected.
"""
import math, sys
import numpy as np
from PIL import Image
import charon_people as gp

R = dict(gp.RAMPS); SI, CO = gp.SI, gp.CO
R["white"] = [*R["white"][:3], (232, 236, 234)]
R.update({k: [tuple(int(c[i:i+2], 16) for i in (0, 2, 4)) for c in v.split()] for k, v in {
    "glass": "10202c 1c3a4c 34607a 6fa0b4", "blue": "14285c 2146a0 3f78e0 9cc4ff", "lamp": "7a1414 d02a22 ff6a4a ffd0b0",
    "night": "0e0e13 1b1c23 2b2d37 484b58", "orange": "6a2a08 b44c10 ec7c20 ffb45c"}.items()})
MATS = list(R)

class Car:
    def __init__(self, w, l, h): self.w, self.l, self.h = w, l, h; self.v = np.zeros((w, l, h), np.uint8)
    def box(self, x0, x1, y0, y1, z0, z1, mat): self.v[max(x0, 0):x1, max(y0, 0):y1, max(z0, 0):z1] = MATS.index(mat) + 1 if mat else 0
    def wheels(self, *ys):
        for y in ys:
            for j in range(-6, 7):
                for z in range(0, 13):
                    d = math.hypot(j, z - 6)
                    if d < 6.4:
                        for x0, x1 in ((0, 4), (self.w - 4, self.w)): self.v[x0:x1, y + j, z] = MATS.index("steel" if d < 2.4 else "night") + 1
                    elif d < 7.6 and z > 5: self.v[:3, y + j, z] = self.v[-3:, y + j, z] = MATS.index("black") + 1
    def mark(self, y, z, rows, mats):
        """On both sides, the right way round on each: y its middle, z its upper edge. A row is a dot high on the screen."""
        n = len(rows[0]); dot = lambda k: math.ceil(k * CO - self.w / 2 * SI + .5)                # The screen's line that shows cube k of a side
        for k in range(min(z + 1, self.h - 1), -1, -1):                                                # The line at z may show the cube above it
            r = dot(z) - dot(k)
            if r < 0: continue
            if r >= len(rows): break
            for i, c in enumerate(rows[r]):
                if c != ".": m = MATS.index(mats[c]) + 1; self.v[-1, y - n // 2 + i, k] = m; self.v[0, y + n // 2 - i, k] = m
    def word(self, y, z, text, mat):
        f = [gp.FONT[c] for c in text]; self.mark(y, z, [".".join(g[r] for g in f) for r in range(5)], {"#": mat})
    def draw(self, turn):
        """Its middle on the ground is at the picture's (w / 2, foot): gives both."""
        r = math.ceil(math.hypot(self.w, self.l) / 2) + 2; W = 2 * r; foot = math.ceil(r * SI + self.h * CO) + 2; H = foot + math.ceil(r * SI) + 2
        py, px = np.mgrid[0:H, 0:W] + .5; gx, u = px - r, foot - py; a = turn * math.pi / 4; c, s = math.cos(a), math.sin(a)
        hit = np.zeros((H, W), int); face = np.zeros((H, W), int); v = np.pad(self.v, 1)          # face: 0 a roof, 1 and 5 its left and right, 2 and 6 back and front
        fx, fy = (5 if s > 0 else 1), (2 if c > 0 else 6); sx, sy = int(np.sign(round(s, 6))), -int(np.sign(round(c, 6)))
        for d in np.arange(r + self.h, -r - 2, -.125):
            Y, Z = u * SI - d * CO, u * CO + d * SI; i = [np.floor(q).astype(int) for q in (gx * c - Y * s + self.w / 2, gx * s + Y * c + self.l / 2, Z)]
            ok = (hit == 0) & (i[0] >= 0) & (i[0] < self.w) & (i[1] >= 0) & (i[1] < self.l) & (i[2] >= 0) & (i[2] < self.h); X1, Y1, Z1 = (q[ok] + 1 for q in i); m = v[X1, Y1, Z1]
            f = np.where(v[X1, Y1, Z1 + 1] == 0, 0, np.where((sx != 0) & (v[X1 + sx, Y1, Z1] == 0), fx, fy)); hit[ok] = m; face[ok] = np.where(m > 0, f, 0)
        # The light comes from the upper left: of the four sides, the ones that look there are lighter
        lv = {0: 3}
        for f, (nx, ny) in {1: (-1, 0), 5: (1, 0), 2: (0, -1), 6: (0, 1)}.items(): X, Y = nx * c + ny * s, -nx * s + ny * c; lv[f] = 2 if -.75 * X + .25 * Y > -.3 else 1
        out = np.zeros((H, W, 4), np.uint8); on = hit > 0
        for f, k in lv.items():
            for m in np.unique(hit[on & (face == f)]): q = (hit == m) & (face == f); out[q] = (*R[MATS[m - 1]][k], 255)
        for dy in (1,):                                                                                # A bright edge along the roof, a dark one where it ends
            e = on & (face != 0) & np.roll(on & (face == 0), dy, 0)
            for m in np.unique(hit[e]): out[e & (hit == m)] = (*R[MATS[m - 1]][3], 255)
        g = np.zeros_like(on)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): g |= np.roll(on, (dy, dx), (0, 1))
        out[g & ~on] = (18, 14, 18, 255); return Image.fromarray(out, "RGBA"), r, foot

STAFF = "...#... .#####. ##.#... .###... ...###. ...#.## .#####. ...#... ...#...".split()

def lights(c, y, z, on, a="lamp", b="blue"):
    w = c.w; c.box(4, w - 4, y, y + 4, z, z + 1, "steel"); c.box(5, w // 2 - 1, y, y + 4, z + 1, z + 4, a if on == 0 else "night"); c.box(w // 2 + 1, w - 5, y, y + 4, z + 1, z + 4, b if on else "night")
def cab(c, y0, y1, z, mat):
    """From y0 to the front: bonnet, windows all round, lamps and bumper."""
    w = c.w; c.box(1, w - 1, y0, y1, 5, 17, mat); c.box(2, w - 2, y0, y1 - 8, 17, z, mat); c.box(1, w - 1, y0 + 3, y1 - 11, 18, z - 3, "glass"); c.box(4, w - 4, y1 - 10, y1 - 8, 18, z - 2, "glass")
    c.box(2, 8, y1 - 1, y1, 10, 14, "bone"); c.box(w - 8, w - 2, y1 - 1, y1, 10, 14, "bone"); c.box(9, w - 9, y1 - 1, y1, 8, 14, "night"); c.box(0, w, y1 - 2, y1, 5, 8, "steel")

def ambulance(on):
    c = Car(30, 80, 42); c.box(1, 29, 2, 56, 5, 36, "white"); cab(c, 56, 79, 29, "white")
    c.box(0, 30, 2, 71, 12, 15, "orange"); c.box(1, 29, 2, 56, 12, 15, "orange"); c.box(4, 26, 1, 2, 8, 33, "white"); c.box(15, 16, 1, 2, 8, 33, "steel")
    c.word(30, 25, "AMBULANCE", "red"); c.mark(8, 33, STAFF, {"#": "blue"}); c.box(10, 20, 20, 34, 36, 37, "steel"); lights(c, 48, 36, on); c.wheels(14, 66); return c
def government(on):
    c = Car(28, 68, 34); c.box(1, 27, 2, 48, 5, 18, "night"); c.box(2, 26, 3, 48, 18, 28, "night"); cab(c, 46, 67, 28, "night"); c.box(1, 27, 6, 26, 19, 25, "glass"); c.box(1, 27, 30, 46, 19, 25, "glass")
    c.box(0, 28, 8, 58, 6, 7, "steel"); c.word(33, 16, "GOV", "bone"); c.box(4, 24, 1, 3, 10, 13, "lamp"); lights(c, 40, 28, on); c.wheels(13, 55); return c
def army(on):
    c = Car(30, 84, 42); c.box(1, 29, 1, 56, 8, 14, "olive")
    for y in range(2, 55): h = 36 - (1 if (y // 9) % 2 else 0); c.box(1, 29, y, y + 1, 14, h - 3, "sand" if y % 9 else "dark"); c.box(3, 27, y, y + 1, h - 3, h, "sand" if y % 9 else "dark")
    cab(c, 58, 83, 31, "olive"); c.box(5, 25, 1, 2, 14, 30, "black"); c.word(28, 26, "GOV", "black"); c.mark(44, 27, "..#.. .###. ##.## .###. ..#..".split(), {"#": "red"}); lights(c, 64, 31, on, "orange", "orange"); c.wheels(12, 28, 70); return c
def lab(on, maker="crate"):
    """A laboratory on wheels: windows on what glows inside, vats, vents and a dish, and its maker's name."""
    name, ink, ink2, mark = gp.MAKERS[maker]; c = Car(32, 114, 52); w = c.w
    c.box(1, w - 1, 2, 88, 7, 40, "white"); c.box(0, w, 2, 88, 7, 10, ink); c.box(0, w, 2, 88, 37, 39, ink); cab(c, 90, 113, 31, ink); c.box(4, w - 4, 88, 90, 10, 16, "night")
    for y in (6, 20):                                                                             # Windows: someone's work in green light
        c.box(0, w, y, y + 11, 21, 34, "steel"); c.box(0, w, y + 1, y + 10, 22, 33, "glow"); c.box(0, w, y + 3 + 3 * on, y + 5 + 3 * on, 22, 28, "olive"); c.box(0, w, y + 7 - 2 * on, y + 8 - 2 * on, 22, 26, "olive")
    c.mark(43, 34, mark.split(), {"#": ink, "+": "sand" if ink2 == "bone" else ink2}); c.word(66, 31, name, ink); c.word(66, 20, "LAB", "night")
    for y in (12, 24, 36): c.box(6, 14, y, y + 8, 40, 46, "steel"); c.box(7, 13, y + 1, y + 7, 46, 47, "glow")   # Vats
    c.box(19, 27, 12, 24, 40, 43, "steel"); c.box(21, 25, 14, 22, 43, 44, "night"); c.box(20, 27, 32, 44, 40, 42, "night")
    for x in range(-7, 8):
        for y in range(-7, 8):
            d = math.hypot(x, y)
            if d < 7.3: c.v[16 + x, 72 + y, 44 + int(d * d / 14)] = MATS.index("bone" if d < 6 else "steel") + 1
    c.box(15, 18, 71, 74, 40, 45, "steel"); c.box(16, 17, 72, 73, 45, 50, "lamp" if on else "night"); lights(c, 94, 31, on, "orange", "orange"); c.wheels(16, 32, 100); return c
LENGTH = {"ambulance": 80, "government": 68, "army": 84, "lab": 114}
def wreck(c, seed):
    """Burnt out: black and rust, the glass gone, holes in the roof."""
    g = np.random.default_rng(seed); name = np.array([""] + MATS); m = c.v > 0; x, y, z = np.mgrid[0:c.w, 0:c.l, 0:c.h]; at = lambda n: MATS.index(n) + 1; n = np.zeros(c.v.shape)
    for _ in range(9): k = g.normal(0, .17, 3); n += np.sin(k[0] * x + k[1] * y + k[2] * z * 1.6 + g.uniform(0, 6.28))                         # Soft patches
    n += g.normal(0, .5, n.shape); glass = np.isin(name[c.v], ("glass", "glow", "lamp", "blue", "orange", "bone"))
    c.v[m] = at("night"); c.v[m & (n > 1.6)] = at("hair"); c.v[m & (n > 3.4)] = at("rust"); c.v[m & (n < -2.2)] = at("black"); c.v[m & glass] = at("black"); c.v[(z > c.h * .5) & (n < -3.6)] = 0; return c
KINDS = {"ambulance": ambulance, "government": government, "army": army, "lab": lab}

_kept = {}
def car(kind, turn, on=0, **k):
    key = (kind, turn, on, *k.items())
    if key not in _kept: _kept[key] = (wreck(KINDS[kind](0, **k), 3) if on == 2 else KINDS[kind](on, **k)).draw(turn)       # on 2: a wreck
    return _kept[key]

if __name__ == "__main__":
    im = Image.new("RGBA", (400, 460), (58, 56, 62, 255)); y = 0
    for n in KINDS:
        x = 0
        for t in (2, 6, 1) if n != "lab" else (2, 6, 3):
            p, ax, foot = car(n, t, t == 6); b = p.getchannel("A").getbbox(); q = p.crop(b)
            if t in (1, 3) and n in ("lab",): im.alpha_composite(q, (290, 4)); continue
            im.alpha_composite(q, (x + 6, y + 6)); x += q.width + 10; row = q.height if t != 1 else 0; h = max(row, 56)
        y += 66 if n != "army" else 90
    im.crop((0, 0, 400, 360)).resize((1600, 1440), 0).convert("RGB").save(sys.argv[1] + "/cars.png")
