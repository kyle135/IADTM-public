#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Level 1 of Greek's first game: the hospital where the survivor wakes up. For HI=2 (640 x 480) only.

    HI=2 charon_hospital.py <out directory>        writes map.png, the whole floor. For the recording:
    make level1                                   build/level1/scene.bin, by charon_scene_image.py

It plays by itself by the rules of charon_scene.py; story() is what happens, in order. x and y are in
units of two dots, y down the screen. Walls are WALL high on the screen, so each hides what is behind it.
"""
import math, os, sys
import numpy as np
from PIL import Image
import charon_people as gp, charon_scene as gs, charon_cars as gc, charon_drops as gd

assert gp.K == 2, "HI=2 is needed"
LW, LH, FLOOR, WALL, SI = 1040, 1792, 448, 26, gp.SI                 # Four floors, each FLOOR below the last in y: the first, the basement, the second, the third
TWO, THREE = 2 * FLOOR, 3 * FLOOR
MAKING = "charon_furniture" in os.path.basename(sys.argv[0])            # That draws the pictures, and so can't read them
GAME = os.environ.get("CHARON_GAME") == "1"                            # The game has bathrooms and other signs at its lifts and stairs; the recording stays as it was
C = {k: [np.array(c) for c in v] for k, v in gc.R.items()}
HEX = lambda t: [np.array([int(c[i:i + 2], 16) for i in (0, 2, 4)]) for c in t.split()]

# ---- The map -----------------------------------------------------------------------------------------
# Rooms: x0, y0, x1, y1, floor, lit from the start
ROOMS = {"ward": (20, 42, 236, 182, "ward"), "lift": (248, 146, 296, 182, "lift"), "lockers": (308, 42, 440, 182, "lockers"), "stairs": (452, 42, 520, 182, "stairs"), "pharmacy": (532, 42, 696, 182, "pharmacy"),
         "corridor": (20, 194, 696, 286, "corridor"), "lounge": (20, 298, 236, 430, "lounge"), "morgue": (248, 298, 440, 430, "morgue"), "theatre": (452, 298, 696, 430, "theatre"), "reception": (708, 70, 1020, 430, "reception"),
         "kennel": (20, 490, 236, 630, "theatre"), "lift2": (248, 594, 296, 630, "lift"), "trials": (308, 490, 440, 630, "ward"), "stairs0": (452, 490, 520, 630, "stairs"), "lab": (532, 490, 790, 630, "pharmacy"), "board": (802, 490, 1020, 630, "lounge"),
         "hall": (20, 642, 1020, 734, "corridor"), "burner": (20, 746, 236, 878, "lift"), "showers": (248, 746, 440, 878, "morgue"), "store": (452, 746, 696, 878, "lockers"), "vault": (708, 746, 1020, 878, "reception")}
def add(b, rooms): ROOMS.update({n: (x0, y0 + b, x1, y1 + b, look) for n, (x0, y0, x1, y1, look) in rooms.items()})
add(TWO, {"icu": (20, 42, 236, 182, "ward"), "lift3": (248, 146, 296, 182, "lift"), "nursery": (308, 42, 440, 182, "ward"), "stairs2": (452, 42, 520, 182, "stairs"), "billing": (532, 42, 790, 182, "lounge"), "waiting": (802, 42, 1020, 182, "reception"),
          "hall2": (20, 194, 1020, 286, "corridor"), "canteen": (20, 298, 440, 430, "pharmacy"), "kitchen": (452, 298, 696, 430, "theatre"), "gifts": (708, 298, 1020, 430, "lounge")})
add(THREE, {"cells": (20, 42, 236, 182, "lift"), "lift4": (248, 146, 296, 182, "lift"), "naps": (308, 42, 440, 182, "lounge"), "stairs3": (452, 42, 520, 182, "stairs"), "market": (532, 42, 696, 182, "lockers"), "director": (708, 42, 1020, 182, "lounge"),
            "hall3": (20, 194, 1020, 286, "corridor"), "theatre2": (20, 298, 236, 430, "theatre"), "xray": (248, 298, 440, 430, "morgue"), "donors": (452, 298, 1020, 430, "reception")})
# Walls from left to right (x0, x1, y0), 12 deep, and from top to bottom (x0, y0, y1, whether its lower end shows)
ACROSS = [(0, 708, 30), (8, 186, 182), (222, 256, 182), (288, 356, 182), (392, 460, 182), (512, 588, 182), (624, 696, 182), (8, 110, 286), (146, 330, 286), (366, 550, 286), (606, 696, 286), (8, 1032, 430), (248, 296, 134), (696, 850, 58), (906, 1032, 58),
          (8, 1032, 478), (248, 296, 582), (8, 110, 630), (146, 256, 630), (288, 396, 630), (432, 460, 630), (512, 642, 630), (698, 890, 630), (926, 1032, 630), (8, 110, 734), (146, 326, 734), (362, 556, 734), (592, 836, 734), (892, 1032, 734), (8, 1032, 878)]
DOWN = [(8, 42, 430, 0), (236, 42, 182, 0), (296, 42, 182, 0), (440, 42, 182, 0), (520, 42, 182, 0), (696, 42, 210, 1), (696, 270, 430, 0), (236, 298, 430, 0), (440, 298, 430, 0), (1020, 70, 430, 0),
        (8, 490, 878, 0), (236, 490, 630, 0), (296, 490, 630, 0), (440, 490, 630, 0), (520, 490, 630, 0), (790, 490, 630, 0), (1020, 490, 878, 0), (236, 746, 878, 0), (440, 746, 878, 0), (696, 746, 878, 0)]
def gaps(y, *g): e = [8, *[v for q in g for v in q], 1032]; return [(e[i], e[i + 1], y) for i in range(0, len(e), 2)]
STEPS = (460, 512)                                                    # The opening to the stairs, which are above each other
ACROSS += [(0, 1040, TWO + 30), (248, 296, TWO + 134), *gaps(TWO + 182, (110, 146), (256, 288), (356, 392), STEPS, (640, 696), (890, 926)), *gaps(TWO + 286, (200, 256), (556, 592), (836, 892)), (8, 1032, TWO + 430),
           (0, 1040, THREE + 30), (248, 296, THREE + 134), *gaps(THREE + 182, (110, 146), (256, 288), (356, 392), STEPS, (596, 632), (836, 892)), *gaps(THREE + 286, (110, 146), (326, 362), (700, 756)), (8, 1032, THREE + 430)]
DOWN += [(x, b + y0, b + y1, 0) for b, q in ((TWO, ((790, 42, 182), (440, 298, 430), (696, 298, 430))), (THREE, ((696, 42, 182), (236, 298, 430), (440, 298, 430)))) for x, y0, y1 in ((8, 42, 430), (1020, 42, 430), (236, 42, 182), (296, 42, 182), (440, 42, 182), (520, 42, 182), *q)]
# Windows, with the burning city behind them: the middle, the width, the wall's foot
WINDOWS = [(44, 36, 42), (108, 34, 42), (212, 34, 42), *[(x, w, TWO + 42) for x, w in ((48, 40), (110, 40), (172, 40), (560, 40), (760, 44), (836, 48), (910, 48), (984, 48))],
           *[(x, w, THREE + 42) for x, w in ((60, 22), (128, 22), (196, 22), (560, 40), (614, 40), (668, 40), (740, 52), (802, 52), (864, 52), (926, 52), (988, 52))]]
SIGNS = [(130, 194, "WARD", "teal"), (322, 194, "STAFF", "teal"), (556, 194, "PHARMACY", "red"), (486, 42, "STAIRS", "teal"), (878, 70, "", "red"), (780, 70, "ASCLEPIUS HOSPITAL", "teal"), (78, 42, "WARD B", "teal"), (272, 594, "UP", "teal"), (486, 490, "STAIRS", "teal")]
SIGNS += [(x, b + y, t, c) for b, q in ((TWO, ((426, 194, "FLOOR TWO", "teal"), (322, 194, "NURSERY", "teal"), (580, 194, "BILLING", "red"), (846, 194, "WAITING ROOM", "teal"), (640, 42, "PAY HERE", "red"), (230, 298, "CANTEEN", "teal"), (574, 298, "KITCHEN", "teal"), (864, 298, "GIFT SHOP", "red"))),
          (THREE, ((426, 194, "FLOOR THREE", "teal"), (78, 194, "QUIET ROOMS", "teal"), (322, 194, "NAPS", "teal"), (564, 194, "MARKETING", "red"), (790, 194, "THE DIRECTOR", "red"), (728, 298, "OUR DONORS", "teal"), (400, 298, "X RAYS", "red"))) ) for x, y, t, c in q]
# Doors: x0, x1, y0, look
DOORS = {"ward": (186, 222, 182, "door"), "lift": (256, 288, 182, "lift"), "lockers": (356, 392, 182, "door"), "pharmacy": (588, 624, 182, "door"), "lounge": (110, 146, 286, "door"), "morgue": (330, 366, 286, "lift"), "theatre": (550, 606, 286, "door"), "exit": (850, 906, 58, "glass"),
         "kennel": (110, 146, 630, "door"), "lift2": (256, 288, 630, "lift"), "trials": (396, 432, 630, "door"), "lab": (642, 698, 630, "glass"), "board": (890, 926, 630, "door"), "burner": (110, 146, 734, "lift"), "showers": (326, 362, 734, "door"), "store": (556, 592, 734, "door"), "vault": (836, 892, 734, "lift")}
DOORS.update({n: (x0, x1, TWO + y, k) for n, x0, x1, y, k in (("icu", 110, 146, 182, "door"), ("lift3", 256, 288, 182, "lift"), ("nursery", 356, 392, 182, "door"), ("billing", 640, 696, 182, "glass"), ("waiting", 890, 926, 182, "door"), ("canteen", 200, 256, 286, "glass"), ("kitchen", 556, 592, 286, "door"), ("gifts", 836, 892, 286, "glass"))})
DOORS.update({n: (x0, x1, THREE + y, k) for n, x0, x1, y, k in (("cells", 110, 146, 182, "lift"), ("lift4", 256, 288, 182, "lift"), ("naps", 356, 392, 182, "door"), ("market", 596, 632, 182, "door"), ("director", 836, 892, 182, "glass"), ("theatre2", 110, 146, 286, "door"), ("xray", 326, 362, 286, "door"), ("donors", 700, 756, 286, "glass"))})

LEAF, SPECK = gc.MATS.index("olive") + 1, np.random.default_rng(9).choice([0, 1, 1, 2, 2, 3], (99, 99, 260))
# ---- Drawing -----------------------------------------------------------------------------------------
class Block:
    """A thing of small cubes seen straight from the front, at two dots a unit: w across, d deep on the
    screen, h high on the screen. (x, y) of draw() is the middle of its front edge on the ground."""
    def __init__(self, w, d, h): self.v = np.zeros((w, d, h + 1), np.uint8); self.w, self.d, self.h = w, d, h
    def box(self, x0, x1, y0, y1, z0, z1, mat): self.v[max(x0, 0):x1, max(y0, 0):y1, max(z0, 0):z1] = gc.MATS.index(mat) + 1 if mat else 0; return self
    def ball(self, x, y, z, r, mat):
        X, Y, Z = np.mgrid[:self.w, :self.d, :self.h + 1]; self.v[((X - x) ** 2 + ((Y - y) * 1.3) ** 2 + (Z - z) ** 2) < r * r] = gc.MATS.index(mat) + 1; self.v[..., -1] = 0; return self
    def stain(self, x, y, r, seed=0, mat="red"):
        """On whatever is uppermost there."""
        g = np.random.default_rng(seed); X, Y = np.mgrid[:self.w, :self.d]; m = np.zeros(X.shape, bool)
        for _ in range(12): t, d = g.uniform(0, 6.28), g.random() ** .7; m |= np.hypot(X - x - r * d * math.cos(t), (Y - y - r * .8 * d * math.sin(t)) * 1.2) < r * (.5 - .36 * d) + 1
        top = np.where(self.v.any(2), self.h - np.argmax(self.v[..., ::-1] > 0, 2), -1)
        for i, j in zip(*np.nonzero(m & (top >= 0))): self.v[i, j, top[i, j]] = gc.MATS.index(mat) + 1
        return self
    def text(self, x, z, t, mat, y=None):
        """On the front, two dots for one of the letters'."""
        y = self.d - 1 if y is None else y
        for i, c in enumerate(t):
            if c != " ":
                for r, row in enumerate(gp.FONT[c]):
                    for k, q in enumerate(row):
                        if q == "#": self.v[x + 8 * i + 2 * k:x + 8 * i + 2 * k + 2, y, z - 2 * r - 1:z - 2 * r + 1] = gc.MATS.index(mat) + 1
        return self
    def draw(self):
        H = self.d + self.h + 2; out = np.zeros((H, self.w + 2, 4), np.uint8); lv = np.array([[c for c in gc.R[m]] for m in gc.MATS], np.uint8)
        for y in range(self.d):
            for z in range(self.h):
                m = self.v[:, y, z]; on = m > 0
                if not on.any(): continue
                top = self.v[:, y, z + 1] == 0; free = self.v[:, y + 1, z] == 0 if y + 1 < self.d else np.ones(self.w, bool); see = on & (top | free)
                edge = free & (self.v[:, y + 1, max(z - 2, 0)] == 0 if y + 1 < self.d else True); left = np.r_[True, m[:-1] != m[1:]]; l = np.where(top & ~edge, 2, np.where(top, 3, np.where(left & (np.arange(self.w) % 3 > 0), 2, 1))); r = self.h + y - z
                if (m == LEAF).any(): l = np.where(m == LEAF, SPECK[y, z, :self.w], l)
                out[r, 1:-1][see] = np.c_[lv[m[see] - 1, l[see]], np.full(see.sum(), 255)]
        on = out[..., 3] > 0; g = np.zeros_like(on)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): g |= np.roll(on, (dy, dx), (0, 1))
        out[g & ~on] = (18, 14, 18, 255); return Image.fromarray(out, "RGBA")

def bed(kind="made"):
    b = Block(52, 74, 40); [b.box(x, x + 3, y, y + 3, 0, 16, "steel") for x in (2, 47) for y in (3, 70)]
    b.box(1, 51, 2, 73, 9, 12, "steel"); b.box(3, 49, 4, 71, 12, 18, "white"); b.box(1, 51, 0, 3, 9, 38, "steel"); b.box(5, 47, 0, 3, 14, 34, "white"); b.box(1, 51, 71, 74, 8, 24, "steel"); b.box(5, 47, 71, 74, 12, 21, "gown")
    b.box(11, 41, 6, 20, 18, 22, "white")
    if kind == "made": b.box(2, 50, 28, 71, 18, 20, "gown"); b.box(2, 50, 28, 34, 20, 21, "white")
    elif kind == "thrown": b.box(2, 30, 48, 71, 18, 22, "gown"); b.box(0, 14, 40, 66, 8, 21, "gown"); b.box(6, 24, 44, 52, 22, 24, "gown")
    elif kind == "blood": b.box(2, 22, 52, 71, 18, 21, "gown"); b.stain(28, 38, 15, 3); b.stain(20, 58, 7, 4)
    elif kind == "body": b.box(3, 49, 22, 71, 18, 20, "white"); [b.box(x0, x1, y0, y1, 18, z, "white") for x0, x1, y0, y1, z in ((20, 33, 22, 32, 26), (13, 40, 32, 52, 25), (15, 38, 34, 50, 27), (15, 25, 52, 70, 23), (28, 38, 52, 70, 23))]; b.stain(27, 42, 8, 5)
    return b
def drip(): b = Block(22, 14, 76); b.box(1, 21, 6, 8, 0, 2, "steel"); b.box(10, 12, 0, 14, 0, 2, "steel"); b.box(10, 12, 6, 8, 0, 74, "steel"); b.box(4, 18, 6, 8, 72, 74, "steel"); b.box(3, 9, 5, 9, 54, 70, "glow"); b.box(3, 9, 5, 9, 64, 71, "white"); b.box(5, 6, 6, 7, 30, 54, "gown"); return b
def monitor(k=0):
    b = Block(34, 20, 62); b.box(3, 31, 4, 18, 0, 3, "night"); b.box(14, 20, 8, 13, 3, 34, "steel"); b.box(4, 30, 4, 19, 20, 23, "steel"); b.box(2, 32, 3, 19, 34, 60, "steel"); b.box(4, 30, 18, 20, 37, 58, "night"); x = np.arange(24)
    for i in x:
        j = (i - k * 6) % 24; z = 46 + {5: 3, 6: 8, 7: -5, 8: 2}.get(j, 0)
        if k < 4: b.box(5 + i, 6 + i, 19, 20, z, z + 2, "glow")
    if k == 4: b.box(5, 29, 19, 20, 46, 48, "lamp")
    return b
def curtain(): b = Block(6, 78, 60); b.box(1, 5, 0, 78, 57, 60, "steel"); [b.box(1 + (y // 4) % 2, 4 + (y // 4) % 2, y, y + 1, 8, 57, "teal") for y in range(78)]; return b
def locker(k=0):
    b = Block(36, 24, 78); b.box(0, 36, 0, 24, 0, 78, "steel")
    if k == 0: b.box(17, 19, 23, 24, 2, 76, "night"); [b.box(x, x + 8, 23, 24, z, z + 2, "night") for x in (5, 23) for z in (62, 66, 70)]; b.box(14, 16, 23, 24, 34, 42, "night"); b.box(21, 23, 23, 24, 34, 42, "night")
    else: b.box(3, 33, 6, 24, 4, 74, None); b.box(3, 33, 4, 6, 4, 74, "night"); b.box(3, 33, 8, 10, 62, 64, "steel"); k == 1 and (b.box(8, 24, 8, 16, 20, 56, "sand"), b.box(12, 20, 9, 17, 50, 58, "red"), b.box(26, 29, 10, 13, 8, 52, "gun"))
    return b
def bench(): b = Block(90, 20, 18); [b.box(x, x + 4, 4, 17, 0, 14, "steel") for x in (6, 80)]; b.box(0, 90, 2, 19, 14, 18, "hair"); return b
def shelf(k=0):
    b = Block(96, 22, 74); b.box(0, 96, 0, 22, 0, 74, "steel"); g = np.random.default_rng(k)
    for z in (4, 21, 38, 55): b.box(3, 93, 4, 22, z, z + 14, None); b.box(3, 93, 2, 4, z, z + 14, "night"); [b.box(x, x + 7, 12, 20, z, z + int(g.integers(7, 12)), str(g.choice(["white", "red", "teal", "bone", "white", "yellow"]))) for x in range(5, 88, 9) if g.random() < .72]
    return b
def desk(t="RECEPTION"):
    b = Block(230, 40, 40); b.box(0, 230, 6, 40, 0, 34, "white"); b.box(0, 230, 4, 40, 34, 38, "steel"); b.box(0, 230, 39, 40, 8, 14, "teal"); b.text(115 - 5 * len(t), 32, t, "teal")
    b.box(28, 52, 12, 26, 38, 40, "night"); return b
def screen(): b = Block(34, 12, 34); b.box(12, 22, 3, 10, 0, 6, "night"); b.box(0, 34, 3, 11, 6, 32, "night"); b.box(3, 31, 10, 11, 9, 29, "blue"); b.box(6, 20, 10, 12, 22, 24, "gown"); b.box(6, 26, 10, 12, 16, 18, "gown"); return b
def chairs():
    b = Block(112, 26, 38)
    for i in range(4): x = 2 + 28 * i; b.box(x, x + 24, 6, 26, 14, 18, "teal"); b.box(x, x + 24, 2, 6, 14, 37, "teal"); b.box(x + 3, x + 5, 8, 24, 0, 14, "steel"); b.box(x + 19, x + 21, 8, 24, 0, 14, "steel")
    return b
def machine():
    b = Block(50, 24, 72); b.box(0, 50, 0, 24, 0, 72, "red"); b.box(4, 34, 23, 24, 20, 58, "night"); [b.box(6 + 7 * i, 11 + 7 * i, 22, 24, z, z + 9, m) for z in (22, 35, 47) for i, m in enumerate(("white", "teal", "yellow", "glow"))]
    b.box(38, 46, 23, 24, 34, 48, "glow"); b.box(8, 32, 23, 24, 6, 14, "night"); b.text(6, 70, "LYSSA", "bone"); return b
def plant(): b = Block(40, 28, 70); b.box(12, 28, 8, 22, 0, 18, "rust"); [b.ball(x, y, z, r, "olive") for x, y, z, r in ((20, 14, 38, 14), (12, 12, 48, 9), (28, 16, 50, 10), (20, 12, 60, 8))]; return b
def table(k=0): b = Block(56, 96, 34); b.box(20, 36, 34, 62, 0, 20, "steel"); b.box(3, 53, 2, 94, 20, 25, "steel"); b.box(6, 50, 4, 92, 25, 28, "gown"); b.box(12, 44, 6, 18, 28, 31, "white"); b.stain(28, 50, 19, 6); b.stain(18, 74, 9, 7); return b
def lamp(): b = Block(76, 44, 16); X, Y = np.mgrid[:76, :44]; d = np.hypot((X - 38) / 37, (Y - 22) / 21); b.v[:, :, 6:14][d < 1] = gc.MATS.index("steel") + 1; b.v[:, :, 5:7][d < .86] = gc.MATS.index("bone") + 1; return b
def drawers():
    b = Block(120, 26, 74); b.box(0, 120, 0, 26, 0, 74, "steel")
    for i in range(3):
        for j in range(2): x, z = 4 + 39 * i, 5 + 35 * j; b.box(x, x + 35, 25, 26, z, z + 30, "night"); b.box(x + 2, x + 33, 25, 26, z + 2, z + 28, "steel"); b.box(x + 12, x + 23, 25, 26, z + 13, z + 17, "night")
    b.box(43, 78, 14, 26, 5, 35, None); b.box(43, 78, 12, 14, 5, 35, "night"); b.box(45, 76, 14, 26, 8, 11, "steel"); return b
def sofa(): b = Block(96, 40, 36); b.box(0, 96, 2, 12, 0, 35, "rust"); b.box(0, 96, 10, 38, 0, 18, "rust"); b.box(0, 12, 4, 40, 0, 26, "rust"); b.box(84, 96, 4, 40, 0, 26, "rust"); b.box(47, 49, 12, 38, 17, 19, "hair"); return b
def coffee(): b = Block(60, 34, 22); [b.box(x, x + 4, y, y + 4, 0, 16, "hair") for x in (3, 53) for y in (3, 27)]; b.box(0, 60, 0, 34, 16, 20, "dark"); b.box(12, 18, 10, 16, 20, 22, "white"); b.box(36, 50, 12, 24, 20, 21, "bone"); return b
def crib(k=0):
    """Made up, and nobody in it. Pills on strings go round above it: k is how far, 0 to 7 of a third of a turn."""
    b = Block(38, 50, 76); [b.box(x, x + 3, y, y + 3, 0, 30, "steel") for x in (0, 35) for y in (0, 47)]; b.box(1, 37, 1, 49, 9, 13, "white")
    [b.box(x, x + 1, y, y + 2, 12, 28, "white") for x in range(3, 36, 4) for y in (0, 48)]; [b.box(x, x + 2, y, y + 1, 12, 28, "white") for y in range(3, 48, 4) for x in (0, 36)]
    b.box(0, 38, 0, 2, 27, 30, "steel"); b.box(0, 38, 48, 50, 27, 30, "steel"); b.box(0, 2, 0, 50, 27, 30, "steel"); b.box(36, 38, 0, 50, 27, 30, "steel")
    b.box(4, 34, 22, 47, 13, 15, "teal"); b.box(4, 34, 22, 26, 15, 16, "white"); b.box(10, 28, 6, 17, 13, 17, "white")          # A blanket turned down, a pillow
    b.box(18, 20, 0, 2, 30, 74, "steel"); b.box(18, 20, 0, 20, 72, 74, "steel")
    for n, m in enumerate(("red", "teal", "yellow")):
        a = 2 * math.pi * (n + k / 8) / 3; c, d = math.cos(a), math.sin(a); x, y, z = round(18 + 13 * c), round(19 + 13 * d), 58 - 3 * n
        for r in range(14): u, v = round(18 + r * c), round(19 + r * d); b.box(u, u + 2, v, v + 2, 71, 73, "steel")
        b.box(x, x + 1, y, y + 1, z, 71, "white"); b.box(x - 2, x + 3, y - 2, y + 3, z - 4, z, m); b.box(x - 2, x + 3, y - 2, y + 3, z - 8, z - 4, "bone")
    return b
def xray():
    """The X-ray: a table, and what looks at whoever is near it."""
    b = Block(76, 60, 84); b.box(4, 72, 22, 56, 20, 26, "steel"); b.box(8, 68, 25, 53, 26, 29, "white"); [b.box(x, x + 5, y, y + 5, 0, 20, "night") for x in (8, 63) for y in (26, 48)]
    b.box(32, 44, 2, 12, 0, 80, "steel"); b.box(33, 43, 6, 40, 74, 80, "steel"); b.box(24, 52, 28, 48, 60, 76, "white"); b.box(30, 46, 32, 46, 55, 60, "night"); b.box(24, 52, 47, 49, 66, 70, "yellow"); b.box(56, 60, 2, 6, 26, 40, "red"); return b
def pot():
    """The soup of the day."""
    b = Block(64, 50, 50); X, Y = np.mgrid[:64, :50]; d = np.hypot((X - 32) / 31, (Y - 25) / 24); b.v[:, :, 6:40][d < 1] = gc.MATS.index("steel") + 1; b.v[:, :, 34:40][d < .86] = 0; b.v[:, :, 33:36][d < .86] = gc.MATS.index("glow") + 1
    [b.box(x, x + 6, y, y + 6, 0, 8, "night") for x in (12, 46) for y in (8, 36)]; b.box(0, 4, 20, 30, 28, 34, "night"); b.box(60, 64, 20, 30, 28, 34, "night")
    b.box(18, 22, 18, 22, 34, 47, "skin" if "skin" in gc.MATS else "sand"); b.box(15, 25, 17, 23, 43, 48, "skin" if "skin" in gc.MATS else "sand"); b.box(38, 48, 26, 32, 35, 40, "night"); b.box(38, 42, 26, 32, 38, 49, "night"); b.box(30, 33, 12, 40, 36, 38, "hair"); return b      # A hand, a boot, a spoon
def cart(): b = Block(40, 24, 42); [b.box(x, x + 2, y, y + 2, 0, 38, "steel") for x in (1, 37) for y in (2, 20)]; b.box(0, 40, 0, 24, 10, 12, "steel"); b.box(0, 40, 0, 24, 34, 37, "steel"); b.box(6, 14, 6, 14, 37, 41, "white"); b.box(20, 34, 8, 11, 37, 39, "teal"); b.box(8, 30, 6, 18, 12, 20, "gown"); return b
def toilet(mat="white"): b = Block(28, 36, 46); X, Y = np.mgrid[:28, :36]; d = np.hypot((X - 14) / 11.5, (Y - 22) / 13); b.box(8, 20, 8, 28, 0, 12, mat); b.v[:, :, 12:20][d < 1] = gc.MATS.index(mat) + 1; b.v[:, :, 17:20][d < .62] = 0; b.v[:, :, 14:17][d < .62] = gc.MATS.index("glow") + 1; b.box(3, 25, 0, 8, 16, 38, mat); b.box(2, 26, 0, 9, 36, 39, mat); b.box(12, 16, 8, 9, 31, 34, "steel"); return b
def stall(): b = Block(6, 62, 36); b.box(1, 5, 0, 62, 6, 34, "teal"); b.box(1, 5, 59, 62, 0, 36, "steel"); b.box(1, 5, 0, 3, 0, 36, "steel"); return b
def sinks():
    """Two of them and a mirror, which shows nobody."""
    b = Block(96, 30, 72); b.box(0, 96, 0, 4, 0, 70, "steel"); b.box(4, 92, 3, 5, 34, 66, "blue"); [b.box(x, x + 3, 4, 6, 38, 62, "gown") for x in (12, 18, 60)]; b.box(2, 94, 4, 30, 18, 24, "white")
    for x in (10, 56): b.box(x, x + 30, 9, 26, 20, 24, None); b.box(x, x + 30, 9, 26, 18, 20, "gown"); b.box(x + 14, x + 17, 4, 12, 28, 30, "steel"); b.box(x + 14, x + 17, 4, 6, 24, 30, "steel")
    b.box(6, 10, 6, 28, 0, 18, "steel"); b.box(86, 90, 6, 28, 0, 18, "steel"); return b.stain(26, 16, 8, 4)
def barrier():
    """Across stairs that go nowhere any more."""
    b = Block(132, 14, 44); [b.box(x, x + 5, 0, 14, 0, 42, "steel") for x in (4, 123)]
    for x in range(132): b.box(x, x + 1, 6, 10, 8, 16, "yellow" if x // 9 % 2 else "night")
    b.box(0, 132, 5, 11, 22, 42, "yellow"); return b.text(18, 38, "OUT OF ORDER", "night", 11)
MAKE = {f.__name__: f for f in (toilet, stall, sinks, barrier, bed, drip, monitor, curtain, locker, bench, shelf, desk, screen, chairs, machine, plant, table, lamp, drawers, sofa, coffee, cart, pot, crib, xray)}
_kept = {}
def picture(name, *a):
    """One of pictures/, which charon_furniture.py has drawn for the game."""
    with Image.open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "pictures", "_".join([name, *map(str, a)]).replace(" ", "_").lower() + ".png")) as p: return p.convert("RGBA")
def thing(name, *a):
    if (name, a) not in _kept: _kept[name, a] = picture(name, *a) if GAME and not MAKING else MAKE[name](*[v for v in a if v != "clean"]).draw()
    return _kept[name, a]
def put(name, a, x, y, up=0):
    p = thing(name, *a); gs.draw(gs.A.get(("thing", name, *a), lambda: p, p.width / 4, p.height / 2 - .5, None, True), x, y - up)

def thing_w(t): return 8 * len(t) + 6                # How wide the plate with that name is, in dots
# What stands where: name, its look, the middle of its front edge. A bed is 26 x 37 units on the ground
FURNITURE = [("bed", ("empty",), 52, 92), ("bed", ("blood",), 108, 92), ("bed", ("body",), 164, 92), ("bed", ("made",), 212, 92), ("monitor", (0,), 82, 58), ("monitor", (4,), 188, 58), ("curtain", (), 134, 94), ("cart", (), 110, 150),
             ("locker", (0,), 326, 56), ("locker", (0,), 346, 56), ("locker", (1,), 372, 56), ("locker", (0,), 398, 56), ("locker", (0,), 418, 56), ("bench", (), 340, 112), *[("locker", (1,), x, y) for x, y in ((236, 208), (540, 208), (724, 96), (520, 656), (860, 656), (298, TWO + 208), (720, TWO + 208), (1000, TWO + 208), (300, THREE + 208), (720, THREE + 208))],
             ("shelf", (0,), 560, 56), ("shelf", (1,), 612, 56), ("shelf", (2,), 666, 56), ("shelf", (3,), 666, 126), ("shelf", (4,), 560, 126),
             ("bed", ("blood",), 420, 236), ("cart", (), 520, 212), ("chairs", (), 80, 208), ("plant", (), 30, 210), ("plant", (), 684, 210),
             ("sofa", (), 60, 326), ("coffee", (), 62, 358), ("machine", (), 208, 318), ("drawers", (), 282, 314), ("drawers", (), 406, 314), ("bed", ("body",), 290, 384), ("bed", ("body",), 400, 384),
             ("table", (), 640, 384), ("cart", (), 680, 350), ("monitor", (4,), 600, 340), ("cart", (), 480, 330),
             ("desk", (), 930, 150), ("screen", (), 900, 140), ("chairs", (), 760, 300), ("chairs", (), 760, 350), ("chairs", (), 960, 300), ("chairs", (), 960, 350), ("machine", (), 726, 92), ("plant", (), 830, 92), ("plant", (), 926, 92), ("plant", (), 1006, 420), ("plant", (), 722, 420),
             ("drawers", (), 60, 520), ("drawers", (), 176, 520), ("cart", (), 210, 600), ("bed", ("made",), 60, 602), ("bed", ("body",), 330, 540), ("bed", ("blood",), 372, 540), ("monitor", (0,), 352, 506),
             ("tank", (0,), 556, 512), ("tank", (3,), 588, 512), ("tank", (1,), 620, 512), ("tank", (2,), 716, 512), ("tank", (0,), 748, 512), ("tank", (3,), 776, 512), ("table", (), 570, 604), ("shelf", (5,), 740, 580),
             ("desk", ("THE BOARD",), 912, 560), ("screen", (), 880, 550), ("plant", (), 816, 512), ("plant", (), 1006, 512),
             ("machine", (), 40, 768), ("machine", (), 216, 768), ("pallet", (0,), 60, 860), ("table", (), 270, 850), ("curtain", (), 390, 800), ("drip", (), 420, 800),
             ("pallet", (0,), 484, 790), ("pallet", (1,), 530, 790), ("pallet", (1,), 640, 790), ("pallet", (0,), 676, 860), ("pallet", (1,), 484, 860), ("shelf", (6,), 610, 858),
             ("tank", (1,), 730, 776), ("tank", (2,), 762, 776), ("tank", (0,), 960, 776), ("tank", (3,), 992, 776), ("pallet", (0,), 740, 866), ("pallet", (1,), 990, 866),
             ("tv", (0,), 40, 150), ("tv", (1,), 424, 150), ("tv", (2,), 128, 330), ("tv", (3,), 1000, 180), ("tv", (4,), 416, 526), ("tv", (5,), 1000, 600), ("tv", (6,), 548, 580), ("tv", (0,), 420, 860), ("tv", (2,), 470, 420)]
FURNITURE += [(n, a, x, y + TWO) for n, a, x, y in (
    ("bed", ("blood",), 52, 92), ("bed", ("body",), 108, 92), ("bed", ("made",), 172, 92), ("drip", (), 80, 78), ("monitor", (0,), 140, 58), ("monitor", (4,), 206, 58), ("cart", (), 60, 150),
    *[("crib", (), x, y) for x in (323, 345, 403, 425) for y in (90, 138)],
    ("desk", ("BILLING",), 640, 108), ("screen", (), 610, 98), ("screen", (), 676, 98), ("drawers", (), 706, 62), ("plant", (), 546, 72), ("chairs", (), 570, 160), ("tv", (2,), 768, 130),
    ("chairs", (), 840, 100), ("chairs", (), 960, 100), ("chairs", (), 840, 140), ("chairs", (), 970, 140), ("plant", (), 1008, 172), ("tv", (4,), 820, 176),
    ("bed", ("blood",), 740, 231), ("chairs", (), 60, 208), ("plant", (), 1008, 214), ("machine", (), 790, 208), ("cart", (), 330, 262),
    *[("coffee", (), x, y) for x in (70, 140, 320, 390) for y in (350, 396)], ("desk", ("SOUP",), 120, 326), ("pot", (), 262, 372), ("machine", (), 300, 320), ("machine", (), 330, 320), ("tv", (0,), 420, 326), ("plant", (), 32, 424),
    ("table", (), 620, 372), ("shelf", (7,), 500, 314), ("shelf", (8,), 660, 314), ("cart", (), 560, 372), ("desk", ("GIFT SHOP",), 900, 356), ("shelf", (9,), 750, 314), ("plant", (), 1000, 322), ("plant", (), 976, 322), ("pallet", (0,), 750, 410))]
FURNITURE += [(n, a, x, y + THREE) for n, a, x, y in (
    ("bed", ("empty",), 40, 100), ("bed", ("blood",), 216, 100), ("curtain", (), 92, 100), ("curtain", (), 164, 100),
    ("sofa", (), 340, 70), ("sofa", (), 404, 70), ("coffee", (), 372, 100), ("tv", (1,), 424, 150),
    ("pallet", (0,), 560, 92), ("pallet", (1,), 668, 92), ("coffee", (), 614, 80), ("tv", (5,), 548, 166), ("tv", (3,), 680, 166),
    ("desk", ("DIRECTOR",), 864, 112), ("screen", (), 830, 102), ("plant", (), 722, 74), ("plant", (), 1006, 74), ("sofa", (), 750, 164), ("sofa", (), 980, 164), ("tv", (6,), 1000, 128),
    ("cart", (), 210, 262), ("chairs", (), 520, 208), ("plant", (), 660, 210), ("plant", (), 920, 210), ("bed", ("body",), 976, 231),
    ("table", (), 130, 384), ("monitor", (4,), 90, 340), ("cart", (), 180, 350), ("film", (0,), 270, 312), ("film", (1,), 304, 312), ("xray", (), 404, 372), ("desk", ("SMILE",), 292, 414),
    ("tank", (0,), 480, 324), ("tank", (1,), 520, 324), ("tank", (2,), 560, 324), ("tank", (3,), 900, 324), ("tank", (0,), 940, 324), ("tank", (1,), 980, 324), ("sofa", (), 600, 390), ("coffee", (), 600, 420), ("sofa", (), 860, 390), ("machine", (), 1000, 400))]

PATIENTS = {(640, 384): 1, (570, 604): 1, (270, 850): 0, (130, THREE + 384): 2}                     # Who lies on which table: 1 asleep, 2 opened, 3 one arm hanging
def tidy(x, y): return GAME and y < TWO and not (x > 700 and y < FLOOR)     # The basement and the first floor, which nothing has found yet; but for the reception
def tidied():
    """The old room in the basement where he wakes up, and no blood on what is clean."""
    DOORS["trials"] = (344, 380, 630, "door")           # So that the bed in front of it can be rolled either way
    i = ACROSS.index((288, 396, 630)); ACROSS[i:i + 2] = [(288, 344, 630), (380, 460, 630)]
    x0, y0, x1, y1, _ = ROOMS["trials"]; FURNITURE[:] = [q for q in FURNITURE if not (x0 < q[2] < x1 and y0 < q[3] < y1)] + [("bed", ("thrown",), 328, 542), ("monitor", (0,), 352, 506), ("bed", ("made",), 374, 542), ("locker", (0,), 400, 504), ("tv", (6,), 421, 528)]
    new = {"body": "made", "blood": "empty"}; FURNITURE[:] = [(n, (*((new.get(a[0], a[0]),) if n == "bed" else a), "clean") if tidy(x, y) else a, x, y) for n, a, x, y in FURNITURE]
WAYS = []                                       # Lit doors with an arrow: to the walkway, out of it, and into the reception
def route():
    """Two buildings. The second floor's lift is out of order; a walkway leads from there to the third floor, and its stairs to the reception, which one can't get to from the first floor."""
    WAYS.extend(((999, TWO + 194), (180, THREE + 194), (725, 70))); i = DOWN.index((696, 42, 210, 1)); DOWN[i:i + 2] = [(696, 42, 430, 1)]
    SIGNS[:] = [(x, y, "NO", m) if (x, y) == (272, TWO + 146) else (x + 12, y, t, m) if t == "ASCLEPIUS HOSPITAL" else (x, y, t, m) for x, y, t, m in SIGNS]; SIGNS.append((952, TWO + 194, "THE BRIDGE", "teal"))
    beside = {"KITCHEN": 614, "CANTEEN": 280, "GIFT SHOP": 920, "OUR DONORS": 784}; SIGNS[:] = [(beside.get(t, x), y, t, m) for x, y, t, m in SIGNS]       # Not on the doors, which slide away
    FURNITURE[:] = [q for q in FURNITURE if not any(abs(q[2] - x) < 30 and y - 6 < q[3] < y + 30 for x, y in WAYS)]      # Nothing stands in the way
def bathrooms():
    """In the game only. Each takes a piece of the room beside it, and what stood there is gone."""
    new = {"one": (708, 330, 858, 430, "washroom"), "two_": (870, 330, 1020, 430, "washroom"), "soup": (320, TWO + 298, 440, TWO + 430, "washroom"), "throne": (860, THREE + 298, 1020, THREE + 430, "washroom")}; ROOMS.update(new)
    for n, k, v in (("reception", 3, 318), ("canteen", 2, 308), ("donors", 2, 848)): q = list(ROOMS[n]); q[k] = v; ROOMS[n] = tuple(q)
    doors = {"one": 716, "two_": 878, "soup": 326, "throne": 868}; DOORS.update({n: (x, x + 36, ROOMS[n][1] - 12, "door") for n, x in doors.items()})
    def cut(y, x): i = next(i for i, (a, b, v) in enumerate(ACROSS) if v == y and a < x < b); a, b, _ = ACROSS[i]; ACROSS[i:i + 1] = [(a, x, y), (x + 36, b, y)]
    ACROSS.append((696, 1032, 318)); [cut(ROOMS[n][1] - 12, x) for n, x in doors.items()]
    DOWN.extend(((858, 330, 430, 0), (308, TWO + 298, TWO + 430, 0), (848, THREE + 298, THREE + 430, 0)))
    FURNITURE[:] = [q for q in FURNITURE if not any(x0 - 24 < q[2] < x1 + 24 and y0 - 12 < q[3] < y1 + 20 for x0, y0, x1, y1, _ in new.values()) and q[0::3] != ("chairs", 300)]
    FURNITURE[:] = [(n, a, {(236, 208): 298, (540, 208): 545}.get((x, y), x), y) for n, a, x, y in FURNITURE]       # Lockers, from before the signs
    FURNITURE.extend((("chairs", (), 760, 268), ("chairs", (), 900, 268)))
    for n, x, m, y in (("one", 780, 3, 412), ("two_", 942, 3, 412), ("soup", 388, 2, TWO + 412), ("showers", 268, 2, 850)):
        y0 = ROOMS[n][1]; FURNITURE.extend(("toilet", (), x + 28 * i, y0 + 24) for i in range(m)); FURNITURE.extend(("stall", (), x - 14 + 28 * i, y0 + 34) for i in range(m + 1)); FURNITURE.append(("sinks", (), {"one": 800, "two_": 965, "soup": 392, "showers": 350}[n], y))
    FURNITURE.extend((("toilet", ("yellow",), 966, THREE + 332), ("plant", (), 936, THREE + 330), ("plant", (), 996, THREE + 330), ("sinks", (), 966, THREE + 412), ("tv", (2,), 1004, THREE + 366), ("barrier", (), 486, FLOOR + 84)))
    FURNITURE[:] = [(n, (PATIENTS[x, y],) if (x, y) in PATIENTS else a, x, y) for n, a, x, y in FURNITURE]; assert sum(a != () for n, a, *_ in FURNITURE if n == "table") == len(PATIENTS)
    SIGNS[:] = [(q[0] + 10 * (q[2] == "PHARMACY"), *q[1:]) for q in SIGNS if q[2] not in ("STAIRS", "UP")]
    SIGNS.extend((x, y, t, "teal") for x, y, t in ((805, 330, "NUMBER ONE"), (967, 330, "NUMBER TWO"), (400, TWO + 298, "NOT SOUP"), (966, THREE + 298, "THE THRONE"), (287, 746, "NO SINGING"), (272, 146, "UP"), (272, FLOOR + 146, "UP"), (272, TWO + 146, "UP"), (272, THREE + 146, "NO"),
                 (486, 42, "STAIRS DOWN"), (486, FLOOR + 42, "NO STAIRS"), (486, TWO + 42, "STAIRS DOWN"), (486, THREE + 42, "STAIRS DOWN"), (426, 194, "STAIRS"), *[(239 if b == 0 else 236, b + 194, "LIFT") for b in (0, FLOOR, TWO, THREE)]))
if GAME: bathrooms(); tidied(); route()

FLOORS = {"washroom": ("tiles", "5c6c70 7c8e90 92a4a4"), "ward": ("tiles", "46545a 586a70 66797e"), "lockers": ("tiles", "3c444a 4a555b 576369"), "lift": ("plate", "5a646a 76838a 98a4a8"), "stairs": ("steps", "3a4046 5a636a 7f8a90"), "pharmacy": ("tiles", "4c5a58 5f716d 6f837d"), "corridor": ("lino", "404a4e 4d5a5e 596a6c"),
          "lounge": ("wood", "3a2a20 4a3628 5a4432"), "morgue": ("tiles", "36454c 435660 50666f"), "theatre": ("tiles", "3c5450 4b6964 5a7c75"), "reception": ("big", "4a4c50 5a5d61 696d70")}
def floor():
    """The whole level's ground, and what is flat on it."""
    g = np.random.default_rng(5); im = np.zeros((LH * 2, LW * 2, 3)); im[:] = (10, 10, 14); y, x = np.mgrid[:LH * 2, :LW * 2]
    def noise(cell): a = g.random((LH * 2 // cell + 2, LW * 2 // cell + 2)); return np.asarray(Image.fromarray((a * 255).astype(np.uint8)).resize((LW * 2, LH * 2), Image.BICUBIC, (0, 0, LW * 2 / cell, LH * 2 / cell))) / 255.
    dirt = .5 * noise(64) + .3 * noise(24) + .2 * noise(7)
    im[:116, 1416:] = np.array((30, 32, 40)) + 10 * (noise(3)[:116, 1416:, None] > .6)                            # Asphalt before the exit
    for n, (x0, y0, x1, y1, kind) in ROOMS.items():
        s = np.s_[2 * y0:2 * y1, 2 * x0:2 * x1]; X, Y = x[s] - 2 * x0, y[s] - 2 * y0; look, c = FLOORS[kind]; c = HEX(c); a = np.zeros((*X.shape, 3)); a[:] = c[1]
        if look == "tiles": a[((X // 32 + Y // 24) % 2) == 0] = c[2]; a[(X % 32 == 0) | (Y % 24 == 0)] = c[0]
        elif look == "big": a[((X // 64 + Y // 48) % 2) == 0] = c[2]; a[(X % 64 == 0) | (Y % 48 == 0)] = c[0]; a[(X % 64 == 1) | (Y % 48 == 1)] = c[2] + 14
        elif look == "wood": k = Y // 12; a = np.array(c)[(k * 7 + (X + k * 53) // 90) % 3].astype(float); a[(Y % 12 == 0) | ((X + k * 53) % 90 == 0)] = c[0] - 14
        elif look == "lino":
            a[(X // 96) % 2 == 0] = (c[1] + c[2]) / 2; a[X % 96 == 0] = c[0]
            for q, m in ((36, "teal"), (42, "red")): a[(Y >= q * 2) & (Y < q * 2 + 5)] = C[m][1] * .8
        elif look == "plate": a[:] = c[1]; a[((X + Y) % 8 < 2) ^ ((X - Y) % 8 < 2)] = c[2]
        elif look == "steps": k = Y // 18; a = np.array(c)[np.minimum(2, 2 - (Y % 18 > 3) - (Y % 18 > 14))].astype(float) * (.35 + .65 * (Y / Y.max()))[..., None]; a[:, :6] = a[:, -6:] = C["steel"][1] * .7
        im[s] = a * (.74 + .4 * dirt[s])[..., None]
        for e, k in ((np.minimum(X, X.max() - X), .8), (Y, .72)): im[s] *= np.where(e < 10, k + (1 - k) * e / 10, 1)[..., None]
    for x0, x1, y0, y1 in [(d[0], d[1], d[2], d[2] + 12) for d in DOORS.values()] + [*[(*STEPS, b + 182, b + 194) for b in range(0, LH, FLOOR)], *([] if GAME else [(696, 708, 210, 270)])]:                                  # Doorways
        s = np.s_[2 * y0:2 * y1, 2 * x0:2 * x1]; im[s] = HEX("4d5a5e")[0] * (.62 + .3 * dirt[s])[..., None]; im[s][:3] = im[s][-3:] = C["steel"][1] * .7
        if GAME and x1 - x0 < 60 and x0 != STEPS[0]: n = y1 * 2 - y0 * 2; im[s] *= np.linspace(.55, 1, n)[:, None, None]; im[s][8:10] = im[s][13:15] = (24, 27, 30); im[s][10:11] = im[s][15:16] = (118, 124, 126); im[s][-5:-3] = (126, 120, 84)      # The rails, and a worn strip
    def blot(cx, cy, r, c, n=14, flat=.62, seed=0):
        q = np.random.default_rng(seed); s = np.s_[max(0, 2 * cy - 3 * r - 4):2 * cy + 3 * r + 4, max(0, 2 * cx - 3 * r - 4):2 * cx + 3 * r + 4]; X, Y, I = x[s], y[s], im[s]; m = np.zeros(X.shape, bool)
        for _ in range(n): t, d = q.uniform(0, 6.28), q.random() ** .6; u = r * (.55 - .4 * d) + 1; m |= np.hypot(X - 2 * cx - 2 * r * .7 * d * math.cos(t), (Y - 2 * cy - 2 * r * .7 * flat * d * math.sin(t)) / flat) < u
        I[m] = I[m] * .32 + np.array(c) * .68; e = m & ~np.roll(m, 2, 0); I[e] = I[e] * 1.25
    B = (96, 16, 18)
    for i, (cx, cy, r) in enumerate(((112, 112, 12), (170, 160, 8), (204, 176, 9), (206, 206, 13), (420, 256, 14), (460, 232, 7), (330, 270, 9), (640, 398, 20), (600, 380, 10), (578, 300, 15), (578, 270, 12), (290, 404, 11), (900, 200, 15), (800, 240, 9), (880, 90, 10), (980, 390, 12), (60, 390, 13), (345, 150, 7), (610, 150, 10), *[(cx, cy + b, r) for b, k in ((TWO, ((120, 140, 12), (668, 230, 15), (620, 398, 18), (640, 340, 9), (908, 160, 13), (228, 330, 14), (360, 420, 10), (300, 236, 11), (486, 250, 8))), (THREE, ((130, 140, 15), (614, 130, 9), (864, 150, 16), (864, 236, 11), (400, 250, 13), (130, 400, 17), (728, 340, 14), (560, 240, 10)))) for cx, cy, r in k])): tidy(cx, cy) or blot(cx, cy, r, B, seed=i)
    for x0, y0, x1, y1 in ((578, 276, 560, 214), (560, 214, 470, 236), (206, 206, 262, 218), (900, 200, 884, 96), (128, 300, 128, 262)):               # Something was dragged
        if tidy(x0, y0): continue
        n = int(math.dist((x0, y0), (x1, y1)) * 2)
        for w_ in (-5, 4):
            for i in range(n):
                if g.random() < .86: cx, cy = 2 * (x0 + (x1 - x0) * i / n) + w_ + 2 * math.sin(i * .05), 2 * (y0 + (y1 - y0) * i / n) + w_ * .6; X, Y = int(cx), int(cy); im[Y:Y + 2, X:X + 3] = im[Y:Y + 2, X:X + 3] * .5 + np.array(B) * .5
    for _ in range(170):                                                                          # Papers and pills
        n = str(g.choice(["ward", "corridor", "corridor", "pharmacy", "pharmacy", "reception", "reception", "lockers", "lounge", "hall2", "hall2", "hall3", "hall3", "billing", "billing", "waiting", "market", "director", "canteen"])); x0, y0, x1, y1, _k = ROOMS[n]; X, Y = int(2 * g.uniform(x0 + 6, x1 - 12)), int(2 * g.uniform(y0 + 8, y1 - 8))
        if n == "pharmacy" or g.random() < .3:
            for _i in range(6): u, v = X + int(g.integers(-12, 12)), Y + int(g.integers(-8, 8)); im[v:v + 2, u:u + 2] = C["red"][2]; im[v:v + 2, u + 2:u + 4] = C["bone"][2]
        else: k = int(g.integers(-3, 4)); [im.__setitem__((slice(Y + r, Y + r + 1), slice(X + k * r // 8, X + k * r // 8 + 13)), np.array((196, 200, 192)) * (.62 if r % 3 == 1 and 0 < r < 9 else .8)) for r in range(10)]
    for ax0, ax1, ay in ACROSS:                                                                  # Shadows below the walls
        s = np.s_[2 * (ay + 12):2 * (ay + 12) + 14, 2 * ax0:2 * ax1]; im[s] *= np.linspace(.5, .95, 14)[:im[s].shape[0], None, None]
    p = Image.fromarray(im.clip(0, 255).astype(np.uint8), "RGB"); return p.quantize(40, dither=Image.Dither.NONE).convert("RGB")

# ---- Advertising, and warnings of the outbreak -------------------------------------------------------
def ink(n, k=2): return gc.R[n][k]
def letters(a, x, y, t, c, k):
    """k dots for each of a letter's; the left edge at x."""
    for i, ch in enumerate(t):
        for r, row in enumerate(gp.FONT[ch]):
            for j, q in enumerate(row):
                if q == "#": a[y + k * r:y + k * r + k, x + k * (4 * i + j):x + k * (4 * i + j) + k] = c
def mark(a, x, y, rows, c, c2, k):
    for r, row in enumerate(rows):
        for j, q in enumerate(row):
            if q in "#+": a[y + k * r:y + k * r + k, x + k * j:x + k * j + k] = c if q == "#" else c2
HAZARD = "....###.... ..##...##.. .#.......#. .##.....##. #.##...##.# #...###...# #..#####..# .#..###..#. .#.##.##.#. ..##...##.. ....###....".split()
#         Maker, its name or a claim in large letters, small print
ADS = {"lethe":  ("crate", "LETHE", "FORGET WHY YOU CAME"), "lethe2": ("crate", "FORGET IT", "LETHE  ASK YOUR DOCTOR WHO YOU ARE"), "lethe3": ("crate", "LETHE KIDS", "NOW WITH LESS CHILDHOOD"),
       "lyssa":  ("crate2", "LYSSA", "BITE THE DAY"), "lyssa2": ("crate2", "GOOD BOY", "LYSSA  NOW FOR PEOPLE"), "lyssa3": ("crate2", "SO ANGRY", "SO PRODUCTIVE  LYSSA AT WORK"),
       "ker":    ("toxic", "KER", "ONE PILL A LIFETIME"), "ker2": ("toxic", "NO REFUNDS", "KER  NOBODY HAS EVER COMPLAINED"),
       "ate":    ("fuel", "ATE", "FEEL THE BURN  IT IS REAL"), "ate2": ("fuel", "HOT FLUSH", "ATE  STAND BACK FROM OTHERS"),
       "ara":    ("rust", "ARA", "WE SEE YOU GET BETTER"), "ara2": ("rust", "WE KNOW", "ARA  YOU LEFT THE STOVE ON")}
WARN = {"outbreak": ("NEW OUTBREAK", "PLEASE ACT SURPRISED"), "bitten": ("BITTEN", "TELL A NURSE  THEN RUN"), "wash": ("WASH HANDS", "ALL OF THEM"), "calm": ("KEEP CALM", "THE SCREAMING IS ROUTINE"), "stop": ("QUARANTINE", "YOU ARE ON THE WRONG SIDE"),
        "lock": ("LOCKDOWN", "THANK YOU FOR STAYING FOREVER"), "days": ("OUTBREAK", "NO DAYS SINCE THE LAST ONE")}
# What the loudspeakers say, in this order: the end of the world, and how each maker's cure is the next one's illness. What is behind it all
# isn't said, only hinted at (doc/STORY.md). Two lines of at most 36 letters each
ADVICE = {"water": 132, "walk": 116, "sleep": 148, "doctor": 164}         # The hospital's own advice, by how wide it is: charon_signs.py has the words
PAPER = {"crate": ("bone", "red", "white"), "crate2": ("teal", "bone", "bone"), "toxic": ("yellow", "black", "black"), "fuel": ("red", "bone", "yellow"), "rust": ("sand", "black", "bone")}
def poster(n, clean=False):
    if (n, clean) not in _posters: _posters[n, clean] = picture("sign", n, *["clean"] * clean) if GAME and not MAKING else printed(n)
    return _posters[n, clean]
_posters = {}
def few_colors(n, colors, size=None):
    """A poster for the triangle engine, whose textures share one set of colours."""
    p = poster(n).convert("RGB"); p = p if size is None else p.resize(size, Image.LANCZOS if GAME else Image.NEAREST); return p.quantize(colors, Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB") if GAME and not MAKING else p
def printed(n):
    if n in ADVICE: return Image.new("RGB", (ADVICE[n], 44))
    """On a wall, 44 dots high, as wide as its words. Large letters are twice the small ones."""
    if n in WARN:
        big_, tiny = WARN[n]; w = max(8 * len(big_), 4 * len(tiny)) + 40; a = np.zeros((44, w, 3), np.uint8); a[:] = ink("yellow"); Y, X = np.mgrid[:44, :w]; e = (Y < 5) | (Y > 38); a[e] = np.where(((X + Y) // 5 % 2)[e][:, None], ink("yellow"), ink("black", 0)); c = ink("black", 0)
        mark(a, 6, 11, HAZARD, c, c, 2); letters(a, 34, 13, big_, c, 2); letters(a, 34, 28, tiny, c, 1)
    else:
        maker, big_, tiny = ADS[n]; ground, text, second = PAPER[maker]; rows = gp.MAKERS[maker][3].split(); m = 2 * len(rows[0]); w = max(8 * len(big_), 4 * len(tiny)) + m + 16; a = np.zeros((44, w, 3), np.uint8); a[:] = ink(ground); a[:2] = a[-2:] = ink(ground, 3); a[:, :2] = a[:, -2:] = ink(ground, 1)
        c = ink("red") if maker == "crate" else ink(text, 3 if text == "bone" else 0); c2 = ink("white") if maker == "crate" else ink("yellow" if maker == "fuel" else second, 2)
        if maker == "crate": a[8:36, 4:m + 10] = ink("teal", 1)
        mark(a, 7, 22 - len(rows), rows, c, c2, 2); letters(a, m + 13, 11, big_, ink("red", 1) if maker == "crate" else c, 2); letters(a, m + 13, 28, tiny, ink("black", 0) if maker in ("crate", "rust", "toxic") else c, 1)
    a[0] = a[-1] = a[:, 0] = a[:, -1] = (18, 14, 18); return Image.fromarray(np.dstack([a, np.full(a.shape[:2], 255, np.uint8)]), "RGBA")
class Made:
    def __init__(self, im): self.im = im
    def draw(self): return self.im
def tv(k=0):
    """An old television on a small table: it goes through the makers' advertising, a warning and snow."""
    a = np.zeros((84, 60, 4), np.uint8); b = a[..., :3]; Y, X = np.mgrid[:84, :60]; line = (18, 14, 18)
    def box(x0, x1, y0, y1, c): a[y0:y1, x0:x1] = (*line, 255); a[y0 + 1:y1 - 1, x0 + 1:x1 - 1] = (*c, 255)
    for x in (8, 48): box(x, x + 5, 62, 84, ink("hair"))
    box(3, 57, 58, 65, ink("dark")); a[59, 4:56, :3] = ink("dark", 3)
    for i in range(12): a[11 - i, [29 - i, 30 - i, 30 + i, 31 + i]] = (*ink("steel"), 255)                      # The aerial
    box(4, 56, 10, 59, ink("rust", 1)); a[11:14, 5:55, :3] = ink("rust", 2); a[15:55, 7:44] = (*line, 255); r = (np.abs(X - 25) / 17.5) ** 5 + (np.abs(Y - 34.5) / 18.5) ** 5 < 1          # A bulging screen
    for y, m in ((20, "bone"), (29, "bone")): a[y:y + 6, 47:53] = (*ink(m), 255); a[y + 1:y + 3, 49:51, :3] = line
    for y in range(40, 54, 3): a[y, 47:53, :3] = line
    if k == 6: g = np.random.default_rng(3).integers(0, 3, (84, 60)); b[r] = np.array([ink("night", 1), ink("steel", 1), ink("white")])[g[r]]
    else:
        maker = (*("crate", "crate2", "fuel", "toxic", "rust"), None)[k]; c = ink({"crate": "bone", "crate2": "teal", "fuel": "red", "toxic": "yellow", "rust": "sand"}.get(maker, "yellow")); b[r] = c
        if maker: name, _, _, rows = gp.MAKERS[maker]; rows = rows.split(); dark = maker in ("toxic", "rust"); m = ink("red") if maker == "crate" else ink("black", 0) if dark else ink("bone", 3); mark(b, 25 - len(rows[0]), 19, rows, m, ink("white" if maker == "crate" else "yellow"), 2); letters(b, 26 - 2 * len(name), 43, name, m, 1)
        else: mark(b, 14, 18, HAZARD, ink("black", 0), ink("black", 0), 2); letters(b, 20, 44, "RUN", ink("red", 1), 1)
    b[(np.abs(X - 14) + np.abs(Y - 21) < 3) & r] = ink("white", 3); return Made(Image.fromarray(a, "RGBA"))
def tank(k=0):
    """Glass, green, and somebody in it."""
    a = np.zeros((104, 50, 4), np.uint8); Y, X = np.mgrid[:104, :50]; a[8:96, 3:47] = (*ink("glow", 0), 255); a[8:96, 3:9] = (*ink("glow", 1), 255); a[8:96, 42:47] = (*ink("ghoul", 0), 255)
    d = np.zeros((104, 50), bool)
    for cx, cy, rx, ry in ((25, 34, 7, 8), (25, 54, 9, 15), (20, 76, 4, 14), (30, 76, 4, 14), (13, 54, 3, 13), (37, 54, 3, 13)): d |= ((X - cx) / rx) ** 2 + ((Y - cy + k) / ry) ** 2 < 1
    a[d] = (*ink("ghoul", 1), 255); d &= X < 24; a[d] = (*ink("ghoul", 2), 255)
    for i in range(7): y, x = 12 + (i * 23 + 80 - 12 * k) % 80, 10 + i * 17 % 30; a[y:y + 2, x:x + 2] = (*ink("glow", 2), 255)
    for s in (np.s_[:10], np.s_[92:]): a[s] = (*ink("steel"), 255); a[s][:2] = (*ink("steel", 3), 255); a[s][-2:] = (*ink("steel", 0), 255)
    a[:, 0] = a[:, -1] = a[0] = a[-1] = (18, 14, 18, 255); return Made(Image.fromarray(a, "RGBA"))
def pallet(k=0):
    """The makers' crates, stacked."""
    p = gp.solid(("crate", "crate2")[k]); im = Image.new("RGBA", (p.width * 2 - 8, p.height * 2 - 14)); [im.alpha_composite(p, q) for q in ((p.width // 2 - 4, 0), (0, p.height - 14), (p.width - 8, p.height - 14))]; return Made(im)
def film(k=0):
    """Two pictures on a lit screen: somebody's ribs, with a duck behind them; a hand with too many fingers."""
    a = np.zeros((56, 60, 4), np.uint8); a[:44] = (*ink("steel", 1), 255); a[2:42, 2:58] = (*ink("blue", 0), 255); c, y = ink("bone", 3), ink("yellow", 3)
    if k == 0:
        a[5:40, 29:32, :3] = c
        for i in range(6):
            for x in range(24): v = 6 + 5 * i + (x * x) // 90; v < 40 and [a.__setitem__((v, q, slice(0, 3)), c) for q in (31 + x, 29 - x)]
        mark(a[..., :3], 33, 20, "...##. ...### #..#.. ####.. .###..".split(), y, y, 2)
    else:
        a[28:40, 20:40, :3] = c; a[30:39, 22:38, :3] = ink("blue", 0); [a.__setitem__((slice(6 + abs(i - 3) * 2, 27), slice(14 + 5 * i, 16 + 5 * i), slice(0, 3)), c) for i in range(7)]; [a.__setitem__((v, slice(13, 48), slice(0, 3)), ink("blue", 0)) for v in (14, 21)]
    a[0] = a[43] = a[:44, 0] = a[:44, -1] = (18, 14, 18, 255); return Made(Image.fromarray(a, "RGBA"))
MAKE.update({f.__name__: f for f in (tv, tank, pallet, film)})
# On the walls: what, its middle, the wall's foot
def hang():
    """Where there is wall: beside doors and signs, as many as fit. Each goes on with the lists where the last one stopped."""
    out = []; turn = {"ad": 0, "warn": 0}; ads, warn = ["lethe", "lyssa2", "ate", "ker2", "ara", "lethe3", "lyssa", "ate2", "ker", "ara2", "lethe2", "lyssa3"], ["outbreak", "bitten", "calm", "wash", "days", "stop"]
    for a, b, y in ACROSS:
        for x0, y0, x1, y1, _ in ROOMS.values():
            if y0 != y + 12 or x1 - x0 < 100: continue
            signs = sorted((sx - 2 * len(t) - 4, sx + 2 * len(t) + 4) for sx, sy, t, m in SIGNS if sy == y0 and t) + [(x - w / 2 - 2, x + w / 2 + 2) for x, w, y in WINDOWS if y == y0] + [(x - thing(n, *q).width / 4, x + thing(n, *q).width / 4) for n, q, x, y in FURNITURE if y0 < y < y0 + 90 and y - thing(n, *q).height / 2 < y0 - 8 and x0 < x < x1]; signs.sort(); at = max(a, x0) + 5; end = min(b, x1) - 5; n = 0
            signs += [(x - 21, x + 21) for x, y in WAYS if y == y0]
            while True:
                kind = "warn" if (len(out) % 3 == 0) else "ad"; names = (list(ADVICE) if tidy(x0, y) else warn) if kind == "warn" else ads; fit = None
                for k in range(len(names)):
                    name = names[(turn[kind] + k) % len(names)]; w = poster(name).width / 2; hit = [q for q in signs if at < q[1] + 3 and at + w > q[0] - 3]
                    if at + w <= end and not hit: fit = name, w; turn[kind] += k + 1; break
                if fit: out.append((fit[0], at + fit[1] / 2, y0)); at += fit[1] + 26; continue
                later = sorted(q[1] + 6 for q in signs if q[1] + 6 > at)
                if not later: break
                at = later[0]
    return out + [("lock", 962, 70)] + [("way", x, y) for x, y in WAYS]
POSTERS = hang()

TOP = HEX("20262e 2c343d 46515b")
def wall_top(w, d): a = np.zeros((d, w, 3), np.uint8); a[:] = TOP[1]; a[:2] = TOP[0]; a[-2:] = TOP[2]; return a
def wall_face(w, seed=0, signs=(), clean=False):
    h = WALL * 2; a = np.zeros((h, w, 3), np.uint8); a[:] = HEX("8fa09c")[0]; a[24:] = HEX("3f6c6a")[0]; a[22:25] = HEX("c2ccc4")[0]; a[:3] = HEX("647472")[0]; a[-6:] = HEX("22302f")[0]; a[24:-6, ::24] = HEX("345a58")[0]; g = np.random.default_rng(w + seed)
    for _ in range(0 if clean else w // 26):                                                                     # Dirt, cracks, a hand's print in blood
        x, y = int(g.integers(2, max(3, w - 12))), int(g.integers(5, 34)); k = g.random()
        if k < .6: n = int(g.integers(5, 16)); a[y:y + n, x:x + 2] = (a[y:y + n, x:x + 2] * .8).astype(np.uint8)
        elif k < .74 and w > 60: [a.__setitem__((slice(y + 4 - (i % 3 == 1), y + 9 + int(g.integers(0, 14))), slice(x + 3 * i, x + 3 * i + 2)), (112, 20, 22)) for i in range(4)]; a[y + 6:y + 11, x:x + 11] = (112, 20, 22)
    for cx, t, m in signs:
        n = 8 * len(t) + 6; x0 = int(cx - n / 2); a[6:21, x0:x0 + n] = gc.R["bone"][3]; a[20, x0:x0 + n] = gc.R["bone"][1]
        for i, c in enumerate(t):
            if c != " ":
                for r, row in enumerate(gp.FONT[c]):
                    for k, q in enumerate(row):
                        if q == "#": a[8 + 2 * r:10 + 2 * r, x0 + 4 + 8 * i + 2 * k:x0 + 6 + 8 * i + 2 * k] = gc.R[m][1]
    return a
def across(x0, x1, y0, a, b, seed):
    """A piece of a wall from left to right, with holes for its windows."""
    q = np.vstack([wall_top(2 * (b - a), 24), wall_face(2 * (b - a), seed, [(2 * (sx - a), t, m) for sx, sy, t, m in SIGNS if sy == y0 + 12 and a <= sx < b and t and not GAME], tidy(a, y0))]); o = np.full(q.shape[:2], 255, np.uint8)
    for x, w, foot in WINDOWS:
        if foot != y0 + 12 or not a - w < x < b + w: continue
        l, r = int(2 * (x - a) - w), int(2 * (x - a) + w); t, e = 28, 68
        def fill(u, v, y, z, c): q[y:z, max(0, u):max(0, v)] = c; o[y:z, max(0, u):max(0, v)] = 255
        fill(l - 3, r + 3, t - 3, e + 4, ink("steel", 1)); fill(l - 3, r + 3, t - 3, t - 1, ink("steel", 3)); fill(l - 4, r + 4, e, e + 3, ink("steel", 3)); o[t:e, max(0, l):max(0, r)] = 0
        if w < 30: [fill(u, u + 3, t, e, ink("steel", 1)) for u in range(l + 7, r - 3, 10)]                      # Bars
        else: fill((l + r) // 2 - 1, (l + r) // 2 + 2, t, e, ink("steel", 1)); fill(l, r, t + 13, t + 15, ink("steel", 1))
    if GAME:                                                                                     # The frames of the doors, of bent steel
        for d0, d1, dy, _ in DOORS.values():
            for u, v in ((2 * (d0 - a) - 7, 2 * (d0 - a)), (2 * (d1 - a), 2 * (d1 - a) + 7)):
                if dy != y0 or u < 0 or v > q.shape[1] or not (d0 == b or d1 == a): continue
                c = np.array(((58, 64, 68), (128, 136, 138), (106, 114, 116), (98, 106, 108), (90, 98, 100), (72, 78, 82), (36, 40, 44)))[None] * np.linspace(1.05, .8, 52)[:, None, None]; q[24:76, u:v] = c; q[24:27, u:v] = (140, 148, 150); q[70:76, u:v] = (44, 48, 52); q[:24, u:v] = np.array((52, 60, 68)); q[22:24, u:v] = (92, 100, 104)
                for z in (36, 62): q[z:z + 2, u + 3:u + 5] = (52, 56, 60)                         # Screws
    return Image.fromarray(np.dstack([q, o]), "RGBA")
FIRES = [(60, 17), (138, 22), (206, 15), (262, 24), (330, 19), (398, 23), (468, 16)]                      # In the strip below, in units
def city():
    """The city, on fire, as one strip that begins again after 512 units."""
    g = np.random.default_rng(12); W_, H_ = 1024, 46; a = np.zeros((H_, W_, 3), np.uint8); Y, X = np.mgrid[:H_, :W_]; wave = 3 * np.sin(X * 2 * np.pi / 512) + 2 * np.sin(X * 2 * np.pi / 204.8); k = Y + wave + (X + Y) % 2 * 2
    for lim, c in ((0, ink("black", 0)), (9, ink("red", 0)), (19, ink("red", 1)), (28, ink("fire", 0)), (36, ink("fire", 1))): a[k > lim] = c
    for i in range(26):                                                                          # Smoke
        x, y, r = int(g.integers(0, W_)), int(g.integers(0, 14)), int(g.integers(6, 15)); m = ((X - x + 512) % 1024 - 512) ** 2 / 5 + (Y - y) ** 2 * 1.6 < r * r / 2; a[m & ((X + Y) % 2 == 0)] = ink("black", 1)
    for far, c, lit in ((True, ink("red", 0), None), (False, ink("black", 0), ink("fire", 2))):
        x = 0
        while x < W_:
            w = int(g.integers(16, 40)); h = int(g.integers(14, 34) if far else g.integers(6, 27)); e = min(W_, x + w); a[H_ - h:, x:e] = c
            if g.random() < .5: n = int(g.integers(3, 8)); [a.__setitem__((slice(H_ - h, H_ - h + int(n * (j / (e - x)) ** 2 * 2)), x + j), a[H_ - h - 1, x + j]) for j in range(e - x) if h > 18]                     # A corner has come down
            elif g.random() < .5: a[H_ - h - 7:H_ - h, x + w // 2 - 1:x + w // 2 + 1] = c
            if lit is not None: [a.__setitem__((slice(y, y + 2), slice(u, u + 2)), lit) for y in range(H_ - h + 3, H_ - 2, 5) for u in range(x + 3, e - 4, 5) if g.random() < .3]
            x += w + int(g.integers(0, 9))
    for x, y in FIRES:                                                                           # Flames on the roofs
        a[2 * y + 3:, 2 * x - 14:2 * x + 15] = ink("black", 0)
        for j in range(-9, 10):
            n = int((10 - abs(j)) * g.uniform(.6, 1.5)); u = 2 * x + j; b = 2 * y + 4; a[b - n:b, u] = ink("fire", 1); a[b - n * 2 // 3:b, u] = ink("fire", 2); a[b - n // 3:b, u] = ink("fire", 3)
    for x, t, m in ((172, "ASCLEPIUS CARES", "glow"), (620, "LETHE", "bone"), (850, "ATE", "fire")): a[27:36, x - 3:x + 4 * len(t) + 2] = ink("black", 0); letters(a, x, 29, t, ink(m, 2), 1); [a.__setitem__((slice(36, H_), slice(u, u + 2)), ink("black", 0)) for u in (x, x + 4 * len(t) - 4)]
    return rgba(a)
def order():
    """On a lift that isn't going anywhere."""
    if GAME and not MAKING: return picture("order")
    a = np.zeros((34, 60, 3), np.uint8); a[:] = ink("yellow"); a[:2] = a[-2:] = a[:, :2] = a[:, -2:] = ink("black", 0); letters(a, 7, 6, "OUT OF", ink("black", 0), 2); letters(a, 11, 19, "ORDER", ink("red", 1), 2); return rgba(a)
KIND = {**dict.fromkeys(("ward", "kennel", "icu", "kitchen", "theatre", "theatre2", "xray", "trials", "pharmacy"), "medical"), **dict.fromkeys(("morgue", "burner", "cells", "vault"), "vault"), "exit": "exit"}
def leaf(name, side):
    """Half of one of the game's doors, drawn by charon_doors.py: what kind it is, and how it has fared there."""
    x0, x1, y0, look = DOORS[name]; return picture("door", KIND.get(name, {"door": "room"}.get(look, look)), x1 - x0, side, "clean" if tidy(x0, y0) else "bad" if y0 >= THREE else "worn")
def rgba(a): return Image.fromarray(np.dstack([a, np.full(a.shape[:2], 255, np.uint8)]), "RGBA")
def panel(look, w):
    """Half of a door, its top and its face."""
    a = np.zeros((2 * (WALL + 12), w, 3), np.uint8); a[:24] = TOP[0]; f = a[24:]; c = {"door": "gown", "lift": "steel", "glass": "glass"}[look]; R = gc.R[c]; f[:] = R[2 if look != "glass" else 1]; f[:, :2] = R[3]; f[:, -2:] = R[0]; f[:2] = R[3]
    if look == "door": f[8:24, 8:-8] = gc.R["night"][1]; f[9:14, 9:-12] = gc.R["glass"][2]; f[34:38, 2:-2] = R[1]
    if look == "lift": f[:, 6::8] = R[1]
    if look == "glass": f[4:-4, 4:-4] = gc.R["glass"][1]; [f.__setitem__((slice(y, y + 2), slice(max(4, 30 - y // 2), 38 - y // 2)), gc.R["glass"][2]) for y in range(6, 44, 2)]; f[24:27] = gc.R["steel"][2]
    return rgba(a)

class Door:
    def __init__(self, w, name): self.w, self.name = w, name; self.x0, self.x1, self.y0, self.look = DOORS[name]; self.f = 0.0; self.lock = name in ("exit", "theatre", "lift", "lounge", "morgue", "pharmacy", "lift2", "kennel", "trials", "lab", "board", "burner", "showers", "store", "vault") or self.y0 > TWO; self.hold = 0
    def step(self):
        w = self.w; near = lambda a: self.x0 - 14 < a.x < self.x1 + 14 and abs(a.y - self.y0 - 6) < 34; self.hold -= 1
        want = self.hold > 0 or not self.lock and (near(w.hero) or any(near(a) for a in w.who if a.act != "die")); old = self.f; self.f = min(1, max(0, self.f + (.06 if want else -.04)))
        if (old > .5) != (self.f > .5): w.carve(self.x0, self.x1, self.y0, self.y0 + 12, self.f <= .5)
        if old == 0 and self.f > 0 and self.look == "lift": gs.sound(w, "ding", (self.x0 + self.x1) / 2, self.y0); gs.Fx([gs.soft(("ding", o), 60, 26, (255, 226, 120), ((1, o // 3), (.6, o))) for o in (90, 70, 50, 26)], 6, (self.x0 + self.x1) / 2, self.y0 + 16, add=1, front=False)
    def show(self):
        n = (self.x1 - self.x0) // 2; i = gs.A.get(("panel", self.look, n), lambda: panel(self.look, 2 * n), 0, WALL + 12, None, True); k = round(n * self.f * 2) / 2
        if GAME: [gs.draw(gs.A.get(("leaf", self.name, s), lambda: leaf(self.name, s), 0, WALL + 12, None, True), self.x0 + s * n - k * (1 - 2 * s), self.y0 + 12) for s in (0, 1)]; return
        if self.f < 1: gs.draw(i, self.x0 - k, self.y0 + 12); gs.draw(i, self.x0 + n + k, self.y0 + 12)

# What a drug leaves behind: its name in the small print, what he says to it. What he takes for a gun, and its sound, the worse the more Lethe he has had
SIDE = {"lethe": ("FORGETTING WHAT A GUN IS", "WHAT WAS THIS FOR"), "lyssa": ("A TAIL", "IS THAT A TAIL")}
HELD = (("duck", "QUACK"), ("boot", "BANG"), ("bedpan", "PEW PEW"))
class Patient(gs.Hero):
    """The survivor. Until he has found his things he is a patient."""
    who, mode, c, bed, jam, wear = "patient", "lie", 0.0, (52, 92), False, 0; watch = False
    def __init__(self, *a): super().__init__(*a); self.side, self.dose = {k: 0 for k in SIDE}, {k: 0 for k in SIDE}
    # What a drug leaves when it has worn off
    def take(self, k):
        super().take(k)
        if k in SIDE:
            self.dose[k] += 1; self.side[k] = 0; self.w.print = ["SIDE EFFECTS MAY INCLUDE " + SIDE[k][0], 0]; self.holds = None if k == "lethe" else self.holds      # Another one, and it is gone, for now
    def after(self, old):
        """Lethe: he forgets what a gun is, and shoots with what he takes for one. Lyssa: a tail, and he runs up to
        whoever he sees. Each time that he has taken it, it lasts longer; the tail grows, and what he holds gets worse."""
        w = self.w
        for k in SIDE:
            if old[k] > 0 and self.drug[k] <= 0: self.side[k] = min(540, 300 + 80 * (self.dose[k] - 1)); w.count["side effects"] = w.count.get("side effects", 0) + 1; w.say(SIDE[k][1], self.x, self.y - 50, gs.GOLD); gs.sound(w, "quack" if k == "lethe" else "bark", self.x)
            elif self.side[k] > 0 and not w.ride: self.side[k] -= 1
        thing, word = HELD[min(self.dose["lethe"], 3) - 1]; self.holds = thing if self.side["lethe"] > 0 else None
        if self.holds and self.want and w.t % 46 == 0: self.recoil = 0; w.say(word, self.x, self.y - 48, gs.PALE); gs.sound(w, {"duck": "quack", "boot": "swing", "bedpan": "clank"}[thing], self.x)
    def show_tail(self, before):
        if self.side["lyssa"] <= 0 or self.w.beamed(self): return
        back = self.go is not None and (self.go - self.aim) % 8 in (3, 4, 5); d = (self.aim if self.go is None else self.go + 4 * back) % 8
        if (d in (3, 4, 5)) == before: self.put(gs.body(f"tail{min(self.dose['lyssa'], 3)}", d, "idle", self.w.t // 3 % 8), self.x, self.y)
    def step(self):
        self.want_ = None
        if self.jam or self.watch or self.holds: self.gun = 9                                                                # It clicks
        if self.mode == "act": old = dict(self.drug); super().step(); self.after(old)
        elif self.mode == "die": self.vx = self.vy = 0; self.safe = 2; self.lit -= 1; self.pix -= 1; self.c = min(13, self.c + 1 / 5)
        else: self.vx = self.vy = 0; self.safe = 2; self.recoil = 99
    def show(self):
        if self.mode == "act":
            if self.w.beamed(self): self.put(gs.body("mybones", self.aim, *(("run", int(self.phase)) if self.go is not None else ("idle", self.idle // 7 % 8))), self.x, self.y); return
            self.show_tail(True); super().show(); self.show_tail(False); return
        if self.mode == "die": i = gs.body(self.who, self.aim, "die", int(self.c)); self.put(i, self.x, self.y); self.lit > 0 and self.put(i, self.x, self.y, 1); return
        self.c > 336 and gs.draw(gs.soft(("shade", 22), 22, 11, (0, 0, 0), ((1, 70), (.8, 120))), self.x + 12 + 12 * min(1, (self.c - 336) / 66) + 2, self.bed[1] - 5)
        gs.draw(gs.body("patient", 0, "waking", int(self.c) // 4), self.x, self.y - 2 + (.5 if self.c < 30 and self.w.t % 150 < 75 else 0))       # He breathes

class Staff(gs.Foe):
    """Those with a head to inflate: hit by the Second Opinion they don't just fall. The head swells until it bursts, and so do those beside it."""
    pop = None; SWELL = 66
    def inflate(self, x, y):
        if self.act == "die" or self.pop is not None: return
        self.hp = 0; self.hurt(0, x, y); self.pop, self.turn, self.px, self.py = 0, 4, 0, 0; gs.sound(self.w, "swell", self.x, self.y)
    def step(self):
        if self.pop is None: return super().step()
        self.pop += 1; self.lit -= 1
        if self.pop == self.SWELL:
            w = self.w; w.shake = max(w.shake, 3); w.count["heads"] = w.count.get("heads", 0) + 1; w.say("POP", self.x, self.y - 52, gs.HOT); gs.dust(self.x, self.y - 34, 9 if w.t - w.burst > 20 else 3, 18, 1.5)
            m = 7 if w.t - w.burst > 20 else 2; w.burst = w.t
            for i in range(m): a = 2 * math.pi * i / m; w.spark(self.x + 15 * math.cos(a), self.y - 34 + 13 * math.sin(a), "nurse")
            for i in range(4): w.floor.append((gs.splat(i, gs.GOO), self.x + gs.rnd.uniform(-26, 26), self.y + gs.rnd.uniform(-12, 14)))
            gs.sound(w, "pop", self.x, self.y); self.pop, self.look = None, self.look + "-"; near = [a for a in w.who if isinstance(a, Staff) and a.act not in ("die", "climb") and math.hypot(a.x - self.x, (a.y - self.y) / SI) < 46 and w.sees(self.x, self.y, a.x, a.y)]; [a.inflate(self.x, self.y) for a in near]
    def show(self):
        if self.pop is None:
            if self.act == "climb" or not self.w.beamed(self): return super().show()
            n = int(self.c) % 12 if self.act != "die" else int(self.c); i = gs.body("agent" if self.k == "agent" else "bones", self.turn, self.act, n); g = (.45, .45) if self.k == "agent" else (1, 1)      # Inside a man in black is a smaller one
            for add in (0, 1)[:1 + (self.lit > 0)]: gs.draw(i, self.x, self.y, add, 0, *([g] if g != (1, 1) else []))
            return
        f = self.pop / self.SWELL; s = 1 + 2.5 * f ** 1.4; q = .13 * math.sin(self.pop * .62) * min(1, 3 * f); x = self.x + (self.pop // 2 % 2) * f; n = self.look
        gs.draw(gs.body(n + "-", 4, "attack", (0, 1, 2, 1)[self.pop // 5 % 4]), x, self.y)
        gs.draw(gs.A.get(("head", n), lambda: gp.frame(n + "+", 4, "attack", 0), 44, 62 - 20, None, True), x, self.y - 20, 0, 0, (s * (1 + q), s * (1 - q)))

class Giant(gs.Foe):
    """The Head Nurse. She comes in as any other, swells by jerks, stamps and talks; and when she is beaten the air goes out of her."""
    FULL, JERKS, EVERY = 3.4, 7, 24
    def __init__(self, w, x, y): super().__init__(w, "brute", x, y, "nurse"); self.hp = 120; self.size = 1.0; self.age = 0; self.out = 0; self.v = .75; self.stride = 90; self.reach = 74; self.turn = 4; self.words = 12
    def hurt(self, n, x, y):
        if self.age < self.JERKS * self.EVERY + 30 or self.act == "die": self.lit = 2; return
        self.hp -= min(n, 6); self.lit = 2
        if self.hp <= 0: self.w.earn(5000, self.x, self.y - 90); self.act = "die"; self.out = 1; self.c = 0.; gs.sound(self.w, "pfft", self.x, self.y, 1.6); self.w.say("PFFFFFFT", self.x, self.y - 120, gs.PALE); self.a0 = math.atan2(self.y - y, self.x - x)
    def step(self):
        w, h = self.w, self.w.hero; self.age += 1; n = self.age // self.EVERY; self.lit -= 1
        if self.out:                                                                             # Round the room like a balloon that is let go
            self.out += 1; f = min(1, self.out / 170); self.size = self.FULL * (1 - f) ** .8 + .35 * f; a = self.a0 + self.out * .13 + 1.6 * math.sin(self.out * .05); v = 4.2 * (1 - f)
            for k in (0, 1): x, y = self.x + v * math.cos(a) * (1 - k), self.y + v * .75 * math.sin(a) * k; ok = 730 < x < 1000 and 100 < y < 416; self.x, self.y = (x, y) if ok else (self.x, self.y); self.a0 += 0 if ok else .5
            if self.out % 5 == 0 and f < 1: gs.dust(self.x, self.y - 20 * self.size, 1, 14, .4)
            if self.out % 40 == 20 and f < .9: gs.sound(w, "pfft", self.x, self.y); w.say("PFFT", self.x, self.y - 40 * self.size, gs.PALE)
            if self.out == 172: gs.dust(self.x, self.y, 5, 12, .7); gs.sound(w, "ouch", self.x, self.y, .8); w.say("OW", self.x, self.y - 22, gs.PALE)
            return
        if n < self.JERKS + 1:
            if self.age % self.EVERY == 0 and n: gs.sound(w, "swell", self.x, self.y, .8 + .1 * n); w.shake = max(w.shake, 1 + n * .7); gs.dust(self.x, self.y, 6 + n, 14 + n, .8 + .15 * n)
            t = (self.age % self.EVERY) / self.EVERY; k = (self.FULL - 1) / self.JERKS; self.size = 1 + k * max(0, n - 1 + min(1, 3 * t)) if n else 1.0; self.wob = .16 * math.sin(t * 15) * (1 - t) if n else 0; return
        self.size = self.FULL; self.wob = 0; old = self.c, self.act; self.words -= 1; d = math.hypot(h.x - self.x, (h.y - self.y) / SI)
        super().step()
        if self.act == "attack" and old[1] == "attack" and old[0] < 7.4 <= self.c:
            gs.dust(self.x, self.y, 12, 30, 3.6); gs.sound(w, "stomp", self.x, self.y)
            w.shake = 8
            if d < 66: w.struck()
        if self.words <= 0:
            self.words = 130; w.say(gs.rnd.choice(("HOLD STILL", "SMALL PINCH", "NEXT PATIENT", "ALL BETTER")), self.x, self.y - 150, gs.PALE)
    def show(self):
        s = self.size; q = getattr(self, "wob", 0); g = (s * (1 + q), s * (1 - q)); gs.draw(gs.soft(("shade", 46), 46, 23, (0, 0, 0), ((1, 70), (.8, 120))), self.x, self.y, 0, 0, (max(.3, .55 * s), max(.3, .55 * s)))
        if self.out: i = gs.body("nurse", self.out // 4 % 8 if self.out < 170 else 4, "die", 3 if self.out < 170 else 13)
        elif self.age < (self.JERKS + 1) * self.EVERY: i = gs.body("nurse", 4, "attack", (0, 1, 2, 1)[self.age // 6 % 4])
        else: i = gs.body("nurse", self.turn, self.act, int(self.c) % 12)
        gs.draw(i, self.x, self.y, 0, 0, g); self.lit > 0 and gs.draw(i, self.x, self.y, 1, 0, g)

class Hospital(gs.World):
    lw, lh, fence = LW, LH, False
    def __init__(self):
        super().__init__(); self.waves = []; self.solid = [{"k": k, "x": x, "y": y, "r": 12, "hp": 3} for k, x, y in (("crate", 590, 100), ("crate2", 636, 104), ("crate", 452, 660), ("crate2", 700, 560), ("crate", 930, 660), ("crate2", 850, 260), ("crate", 410, TWO + 424), ("crate2", 1000, TWO + 262), ("crate2", 690, THREE + 262), ("crate", 60, THREE + 262), *[("fuel", x, y) for x, y in ((560, 716), (740, 716), (880, 660), (590, TWO + 268), (760, TWO + 262), (930, TWO + 268), (640, THREE + 270), (800, THREE + 264), (930, THREE + 270), (820, 330), (900, 380), (960, 250))])]; self.holes = []
        if GAME: self.solid = [q for q in self.solid if not any(x0 - 26 < q["x"] < x1 + 26 and y0 - 26 < q["y"] < y1 + 26 for n, (x0, y0, x1, y1, k) in ROOMS.items() if k == "washroom")]
        self.cars = [gs.Vehicle(self, "ambulance", 790, 31, 2, 0, 0)]
        self.hero = h = Patient(self, 52, 94); h.arm = "pole"; self.things = [list(f) for f in FURNITURE]; self.target = (52, 120); self.z, self.cx, self.cy = 2.0, 70, 84
        self.map = np.zeros((LH // 2 + 1, LW // 2 + 1), bool); self.map[:] = True
        for x0, y0, x1, y1, _ in ROOMS.values(): self.map[y0 // 2:y1 // 2, x0 // 2:x1 // 2] = False
        self.map[0:29, 354:] = False; [self.map.__setitem__((slice((b + 182) // 2, (b + 194) // 2), slice(230, 256)), False) for b in range(0, LH, FLOOR)]     # Outside; the openings to the stairs
        self.map[105:135, 348:354] = GAME; self.fields = {}; self.props = []
        for x0, x1, y0 in ACROSS: self.carve(x0, x1, y0, y0 + 12, True)
        for n, a, x, y in self.things:
            p = thing(n, *a); w, d = (p.width - 2) / 4, {"bed": 37, "table": 48, "curtain": 39, "desk": 18, "sofa": 20, "coffee": 17, "pot": 25, "crib": 25, "xray": 30, "machine": 17, "tv": 12, "toilet": 18, "stall": 31, "sinks": 15}.get(n, 12); n in ("drip", "lamp", "screen") or self.props.append((x - w, y - d, x + w, y))
        self.block(); self.doors = {n: Door(self, n) for n in DOORS}; self.dark = {n: 1.0 for n in ROOMS if n not in ("ward", "reception")}; self.dark["reception"] = 1.0; self.alarm = self.hud_on = False; self.shine = set(); self.fade = 16; self.ride = None; self.streams = []; self.title = None; self.later = []; self.gone_out = False; self.stuck_lifts = set(); self.stare = None; self.bill = None; self.cost = 5000; self.deaths = 0; self.dying = None; self.given = []; self.wounds = {}; self.paid = {}; self.thrown = self.burst = -99; self.feud = True; self.print = None; self.beam = None
        self.tale = self.tell(); self.drops = []
    # The walls
    def carve(self, x0, x1, y0, y1, shut): self.map[y0 // 2:y1 // 2, x0 // 2:x1 // 2] = shut; self.fields = {}; hasattr(self, "grid") and self.block()
    def block(self):
        """Cells of 6 units where someone's middle can be."""
        gx, gy = np.meshgrid(np.arange(LW // 6) * 6 + 3, np.arange(LH // 6) * 6 + 3); m = np.zeros(gx.shape, bool)
        for dx, dy in ((0, 0), (-9, 0), (9, 0), (0, -6), (0, 6)): m |= self.map[(gy + dy).clip(0, LH - 1) // 2, (gx + dx).clip(0, LW - 1) // 2]
        for d in getattr(self, "doors", {}).values(): m[(gx > d.x0 + 8) & (gx < d.x1 - 8) & (gy > d.y0 - 7) & (gy < d.y0 + 19)] = d.lock and d.f < .5
        for x0, y0, x1, y1 in self.props: m |= (gx > x0 - 9) & (gx < x1 + 9) & (gy > y0 - 6) & (gy < y1 + 6)
        self.grid = m; self.fields = {}
    def solid_at(self, x, y): X, Y = int(x) // 2, int(y) // 2; return not (0 <= X < self.map.shape[1] and 0 <= Y < self.map.shape[0]) or bool(self.map[Y, X])
    def line(self, x0, y0, x1, y1, what):
        n = int(max(abs(x1 - x0), abs(y1 - y0)) / (4 if what is self.map else 1)) + 1; t = np.arange(n + 1) / n; X, Y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t; k = 2 if what is self.map else 6
        return not what[(Y / k).astype(int).clip(0, what.shape[0] - 1), (X / k).astype(int).clip(0, what.shape[1] - 1)].any()
    def sees(self, x0, y0, x1, y1): return self.line(x0, y0, x1, y1, self.map)
    def open(self, x0, y0, x1, y1): return self.line(x0, y0, x1, y1, self.grid)
    def path(self, a, x, y):
        """Where to go next to get to (x, y) round walls and furniture: by the distances from there, cell by cell."""
        if self.line(a.x, a.y, x, y, self.grid): return x, y
        H_, W_ = self.grid.shape; c = (min(max(int(y) // 6, 0), H_ - 1), min(max(int(x) // 6, 0), W_ - 1))
        if c not in self.fields:
            f = np.full((H_, W_), 9999, int); f[c] = 0; new = [c]; k = 0
            while new:
                k += 1; nxt = []
                for j, i in new:
                    for v, u in ((j, i + 1), (j, i - 1), (j + 1, i), (j - 1, i)):
                        if 0 <= v < H_ and 0 <= u < W_ and f[v, u] == 9999 and not self.grid[v, u]: f[v, u] = k; nxt.append((v, u))
                new = nxt
            if len(self.fields) > 40: self.fields = {}
            self.fields[c] = f
        def far(u, v): d = math.hypot(u - a.x, v - a.y) + .1; k = max(1, 16 / d); return a.x + (u - a.x) * k, a.y + (v - a.y) * k          # Not so near that he thinks he is there
        f = self.fields[c]; j, i = min(max(int(a.y) // 6, 0), H_ - 1), min(max(int(a.x) // 6, 0), W_ - 1)
        if f[j, i] == 9999:                                                                      # Pushed against something: the nearest free cell
            q = [(round(math.hypot(v, u)), f[j + v, i + u], j + v, i + u) for v in range(-3, 4) for u in range(-3, 4) if 0 <= j + v < H_ and 0 <= i + u < W_ and f[j + v, i + u] < 9999]
            if not q: return x, y
            _, _, j, i = min(q); return far(i * 6 + 3, j * 6 + 3)
        best = (i * 6 + 3, j * 6 + 3)
        for step in range(14):
            n = min(((f[v, u], v, u) for v in (j - 1, j, j + 1) for u in (i - 1, i, i + 1) if 0 <= v < H_ and 0 <= u < W_ and not (self.grid[j, u] or self.grid[v, i])), default=None)
            if n is None or n[0] >= f[j, i]: break
            j, i = n[1:]
            if step and not self.line(a.x, a.y, i * 6 + 3, j * 6 + 3, self.grid): break
            best = (i * 6 + 3, j * 6 + 3)
        return far(*best)
    def keep(self, a, r):
        r = min(r, 7)
        for x0, y0, x1, y1 in self.props:
            if x0 - r < a.x < x1 + r and y0 - r * .6 < a.y < y1 + r * .6:
                q = [(a.x - x0 + r, -1, 0), (x1 + r - a.x, 1, 0), (a.y - y0 + r * .6, 0, -1), (y1 + r * .6 - a.y, 0, 1)]; d, u, v = min(q); a.x += u * min(d, 2.5); a.y += v * min(d, 2.5)
        for u, v in ((r, 0), (-r, 0), (0, r * .6), (0, -r * .6)):
            for _ in range(4):
                if not self.solid_at(a.x + u, a.y + v): break
                a.x -= .6 * (u > 0) - .6 * (u < 0); a.y -= .6 * (v > 0) - .6 * (v < 0)
    def beamed(self, a):
        """Whether the X-ray is on, in jerks, and a is in its room: then only the bones are seen."""
        if self.beam is None or (self.t - self.beam) % 110 >= 66: return False
        x0, y0, x1, y1, _ = ROOMS["xray"]; return x0 < a.x < x1 and y0 < a.y < y1
    def goal(self, h):
        if h.side["lyssa"] > 0 and h.arm != "pole" and h.mode == "act":                          # Good boy: he runs up to them
            q = [a for a in self.who if a.act not in ("die", "climb") and self.sees(h.x, h.y, a.x, a.y)]; a = min(q, key=lambda a: math.hypot(a.x - h.x, a.y - h.y), default=None)
            if a and 34 < math.hypot(a.x - h.x, a.y - h.y) < 200: return a.x, a.y
        if h.arm == "pole":
            q = [a for a in self.who if a.act not in ("die", "climb") and self.sees(h.x, h.y, a.x, a.y)]; a = min(q, key=lambda a: math.hypot(a.x - h.x, a.y - h.y), default=None)
            if a and 28 < math.hypot(a.x - h.x, a.y - h.y) < 120: return a.x, a.y
        q = [a for a in self.who if a.act not in ("die", "climb") and math.hypot(a.x - h.x, a.y - h.y) < 52]
        if q and h.arm != "pole":                                                                 # Too close: back, to where there is room
            X, Y = sum(a.x for a in q) / len(q), sum(a.y for a in q) / len(q); a = math.atan2(h.y - Y, h.x - X)
            for k in (0, .7, -.7, 1.4, -1.4, 2.1, -2.1):
                u, v = h.x + 46 * math.cos(a + k), h.y + 34 * math.sin(a + k)
                if self.line(h.x, h.y, u, v, self.grid): return u, v
        return self.target
    def shown(self, a): z, cx, cy = self.view(); return abs(a.x - cx) < gs.W / 2 / z + 6 and abs(a.y - 12 - cy) < gs.H / 2 / z + 8 and self.sees(self.hero.x, self.hero.y, a.x, a.y)
    def fall(self, x, y, dx):
        for _ in range(30):
            a = gs.rnd.uniform(0, 6.28); d = gs.rnd.uniform(18, 34); X, Y = x + d * math.cos(a), y + .7 * d * math.sin(a)
            if self.sees(x, y, X, Y) and not self.grid[int(Y) // 6, int(X) // 6]: return X, Y
        return x, y
    def over(self): return self.gone_out
    def busy(self): return True                                        # The tale says what comes next, not the waves
    def swing(self, h):
        def hit():
            a = h.aim * math.pi / 4; [q.hurt(gd.GUNS["pole"][2], h.x, h.y) or self.spark(q.x, q.y - 16, q.k) for q in self.who if q.act not in ("die", "climb") and math.hypot(q.x - h.x, (q.y - h.y) / SI) < 40 and (q.x - h.x) * math.sin(a) - (q.y - h.y) / SI * math.cos(a) > 4]; self.shake = max(self.shake, 1.5)
        self.later.append((self.t + 9, hit))
    def view(self): w, h, b = gs.W / 2 / self.z, gs.H / 2 / self.z, FLOOR * int(self.hero.y // FLOOR); return self.z, min(max(self.cx, w), LW - w), min(max(self.cy, b + h), b + FLOOR - h)
    def camera(self):
        """It follows him; it goes closer when all foes that he can see are close, and back when they are gone."""
        h = self.hero
        if self.stare: gx, gy, goal = self.stare
        elif not self.hud_on: gx, gy, goal = h.x + (8 if h.mode != "act" else 0), h.y - 14, 2.0
        else:
            foes = [a for a in self.who if (a.act != "die" or isinstance(a, Giant) and a.out < 200) and math.hypot(a.x - h.x, a.y - h.y) < 230 and (self.sees(h.x, h.y, a.x, a.y) or a.lit > -90)]; goal = 1.0; gx, gy = h.x + 30 * math.sin(h.aim * math.pi / 4), h.y - 12 - 22 * math.cos(h.aim * math.pi / 4)
            if foes:
                box = [(a.x, a.y, 24 * a.size, 50 * a.size) if isinstance(a, Giant) else (a.x, a.y, 34, 66) if a.k == "brute" else (a.x, a.y, 20, 46) for a in [h] + foes]; x0, x1, y0, y1 = min(b[0] - b[2] for b in box), max(b[0] + b[2] for b in box), min(b[1] - b[3] for b in box), max(b[1] + 14 for b in box); fit = min(gs.W / (x1 - x0), (gs.H - 12) / (y1 - y0))
                self.near = min(self.near + 1, 60) if fit >= 1.42 else 0 if fit < 1.2 else self.near; gx, gy = (x0 + x1 + 2 * h.x) / 4, (y0 + y1 + 2 * h.y - 24) / 4
                if self.near > 12: goal = 1.5 if fit >= 1.4 or self.z > 1.4 and fit >= 1.3 else 1.25
            else: self.near = 0
        self.z += max(-.012, min(.016, (goal - self.z) * .07)); self.z = goal if abs(goal - self.z) < .003 else self.z; self.cx += (gx - self.cx) * .045; self.cy += (gy - self.cy) * .045
    # What happens
    def alive(self): return [a for a in self.who if a.act != "die"]
    def spawn(self, k, x, y): k, look = {"n": ("nurse", gs.rnd.choice(("nurse", "nurse", "nurse2", "nurse2", "nurse3", "nurse3", "nurse4"))), "d": ("doctor", gs.rnd.choice(("doctor", "doctor", "doctor2"))), "i": ("ghoul", "inmate"), "S": ("brute", "surgeon"), "D": ("brute", "director"), "b": ("suit", gs.rnd.choice(("suit", "suit", "suit2"))), "c": ("doctor", gs.rnd.choice(("cook", "cook", "cook2")))}.get(k, (k, k)); self.who.append((Staff if look in gp.STAFF else gs.Foe)(self, k, x, y, look))
    def stream(self, who, x, y, every, door=None):
        self.shine |= {n for n, q in ROOMS.items() if q[0] < x < q[2] and q[1] < y < q[3]}
        if door: self.doors[door].lock = False; self.block()
        self.streams.append([list(who), x, y, every, 0 if not door else 30, door])
    # Hits, and what becomes of him
    def struck(self):
        """The first hit tears his coat, the second leaves him in the hospital gown, the third is the end of him."""
        n = self.count.get("hits", 0); h = self.hero
        if h.wear == 2 and self.deaths and not h.jam: return                                     # The recording: he dies once in a fight, and once when his gun jams
        super().struck()
        if self.count.get("hits", 0) == n: return
        h.safe = 120; h.pix = 32; k = self.by or "wound"; self.wounds[k] = self.wounds.get(k, 0) + 1; h.wear += 1
        if h.wear > 2: h.mode, h.c, h.jam = "die", 0.0, False; self.shake = 5; return
        if h.who in gp.SURVIVOR:
            h.who = gp.SURVIVOR[h.wear]
            for i in range(9): a = 6.28 * i / 9; gs.Fx([gs.soft(("rag", i % 2), 5 - 2 * (i % 2), 3, (199, 162, 92), ((2, 255),))], 24, h.x, h.y - 20, 1.6 * math.cos(a), 1.1 * math.sin(a), drag=.93)
    def dress(self, text):
        h = self.hero; h.wear = 0; h.who = "survivor"; self.say(text, h.x, h.y - 48, gs.GOLD); gs.sound(self, "take", h.x); gs.Fx([gs.soft(("ring", o), 46, 30, (255, 226, 120), ((1, o), (.7, o // 2))) for o in (90, 60, 30)], 5, h.x, h.y, add=1, front=False)
    def boom(self, x, y, big=False):
        super().boom(x, y, big); z, cx, cy = self.view()
        if self.t - self.thrown > (24 if big else 60) and abs(x - cx) < 170 / z and abs(y - cy) < 130 / z and not self.stare: self.thrown = self.t; self.flung += [gs.Flung(self, x, y, 7 * i) for i in range(4 if big else 2)]
    def wait(self, n):
        for _ in range(n): yield
    def wake(self, x, y, first, speed, word):
        """In the bed at (x, y): he wakes up, sits up, gets off it, and stands beside it."""
        h = self.hero; h.bed = x, y; h.x, h.y, h.who, h.arm, h.mode = x, y + 2, "patient", "bare", "lie"
        for i in range(first, gp.WAKE[-1][0] + 1):
            h.c = i
            if i == 206: self.things = [["bed", ("thrown",), x, y] if t[2:] == [x, y] else t for t in self.things]
            if i == 290: self.say(word, h.x + 14, h.y - 58, gs.GOLD)
            if i % speed == 0: yield
        h.x, h.y = x + 24, y - 6; h.mode = "act"; h.go = None; h.aim = 4
    def bed(self):
        """The nearest bed on this floor that nobody is dead in and that he can get out of; and where the wall behind has room for a locker."""
        h = self.hero; b = FLOOR * int(h.y // FLOOR); q = []
        for t in self.things:
            if t[0] != "bed" or t[1] == ("body",) or t[3] // FLOOR != b // FLOOR or self.grid[int(t[3] - 6) // 6, int(t[2] + 24) // 6]: continue
            r = [v for v in ROOMS.values() if v[0] < t[2] < v[2] and v[1] < t[3] < v[3]]
            if not r: continue
            x0, y0, x1, _, _ = r[0]; q += [(math.hypot(t[2] - h.x, t[3] - h.y), abs(x - t[2] - 40), t[2], t[3], x, y0 + 14) for x in range(x0 + 18, x1 - 16, 8) if abs(x - t[2]) > 32 and not self.grid[int(y0 + 34) // 6, x // 6] and not any(abs(x - w[0]) < w[1] / 2 + 10 and abs(w[2] - y0) < 9 for w in WINDOWS) and not any(abs(x - u[2]) < 26 and abs(u[3] - y0 - 14) < 20 for u in self.things)]
        return min(q)[2:]
    def type(self, text, n):
        """One more line of a form."""
        self.bill.append([text, n, 0])
        while self.bill[-1][2] < len(text): self.bill[-1][2] += 2; yield; yield
        self.bill[-1][2] = 99; gs.sound(self, "ding" if text == "TOTAL" else "clank", self.hero.x, None, .35); yield from self.wait(12)
    def discharge(self):
        """What he may take along to the next level: his score, what dying costs by now, and one weapon. All else is the hospital's."""
        h = self.hero; h.drug = {k: 0 for k in h.drug}; h.side = {k: 0 for k in h.side}; h.holds = self.print = None; h.armour = False; self.hud_on = False; self.drops = []; gun = gd.NAMES.get(h.arm, h.arm.upper())
        for i in range(32): self.fade = max(0, 16 - i * .5); yield
        self.fade = 16; self.bill = []; yield from self.wait(40)
        for q in (("DISCHARGE", "PATIENT: YOU, MOSTLY"), ("YOU MAY KEEP", " "), ("  YOUR SCORE", self.score), ("  YOUR DEBT: NEXT DEATH", self.cost), ("  ONE WEAPON", gun + (f"  {h.ammo} LEFT" if h.ammo else "")), ("WE KEEP", " "), ("  COAT", "OURS NOW"), ("  DRUGS", "ALWAYS OURS"), ("  ONE KIDNEY", "YOU SIGNED")): yield from self.type(*q)
        yield from self.wait(60); text = "GET WELL SOMEWHERE ELSE"; self.bill.append([text, "", 0])
        while self.bill[-1][2] < len(text): self.bill[-1][2] += 2; yield; yield
        gs.sound(self, "ding", h.x); yield from self.wait(200); self.bill, self.fade = None, 0; h.wear, h.who = 2, gp.SURVIVOR[2]
        for i in range(32): self.fade = i * .5; yield
        self.fade = 16
    def death(self):
        """What it costs is what he did in this life; then he wakes up in a bed near by and fetches his things."""
        h, c = self.hero, self.count; self.deaths += 1; self.streams = []; self.title = None; back = self.target; h.drug = {k: 0 for k in h.drug}; h.side = {k: 0 for k in h.side}; h.holds = self.print = None; print(self.t, "he dies at", round(h.x), round(h.y), "of", self.wounds)
        for i in range(150):                                                                     # They come and look
            for a in self.who: a.rest = 99
            near = self.alive()
            if i == 70 and near: a = min(near, key=lambda a: math.hypot(a.x - h.x, a.y - h.y)); a.k in gs.SIDES and self.say("NOTHING TO SEE HERE", a.x, a.y - 50, gs.PALE)
            self.fade = min(16, max(0, (150 - i) * .5)); yield
        boss = [a for a in self.alive() if a.k == "brute"]; self.who, self.darts, self.shots, self.drops, self.labels, self.flung = [], [], [], [], [], []; self.hud_on = False; self.chain = self.kills = 0; self.alarm = False
        many = lambda text, n, each: (f"{text}   {n} @  {each}", n * each); new = lambda k: c.get(k, 0) - self.paid.get(k, 0); w = self.wounds.get
        q = [("RESURRECTION, BASIC", self.cost), many("BULLETS REMOVED", w("bullet", 0), 200), many("NEEDLES REMOVED", w("needle", 0), 100), many("WOUNDS, VARIOUS", w("wound", 0), 150), ("COAT, REPLACED", 450), ("BED, USED", 750), ("WAITING ROOM MUSIC", 300), many("HEADS, POPPED", new("heads"), 50), many("SIDE EFFECTS, YOURS", new("side effects"), 300), ("LETHE (YOU ASKED FOR IT)", 400 * new("took lethe"))]; q = [v for v in q if v[1]]
        total = sum(v for _, v in q); print("the bill:", q, total, "of", self.score); assert total <= self.score, "he can't pay"; self.cost *= 2; self.paid = {k: c.get(k, 0) for k in ("heads", "took lethe", "side effects")}; self.wounds = {}
        self.fade = 16; self.bill = []; yield from self.wait(40)
        for text, n in [("ASCLEPIUS HOSPITAL", "PATIENT: YOU" if self.deaths == 1 else "PATIENT: YOU AGAIN"), *q, ("TOTAL", total), ("YOUR SCORE", self.score)]:
            if text == "TOTAL": yield from self.wait(20)
            yield from self.type(text, n)
        yield from self.wait(50); had = self.score
        for i in range(1, 61): self.bill[-1][1] = self.score = self.shown_score = had - total * i // 60; i % 6 or gs.sound(self, "clank", h.x, None, .2); yield
        gs.sound(self, "ding", h.x); yield from self.wait(30); text = "THANK YOU FOR DYING WITH US" if self.deaths == 1 else "WE VALUE YOUR LOYALTY"; self.bill.append([text, "", 0])
        while self.bill[-1][2] < len(text): self.bill[-1][2] += 2; yield; yield
        yield from self.wait(150); self.things = [t for t in self.things if t[0] != "locker" or t[2:] not in self.given]; x, y, lx, ly = self.bed(); self.given.append([lx, ly]); room = next(n for n, r in ROOMS.items() if r[0] < x < r[2] and r[1] < y < r[3]); self.bill, self.fade = None, 0; h.x, h.y = x, y + 2; self.target = (x, y); self.z, self.cx, self.cy = 2.0, x, y; self.shine.add(room); self.dark[room] = 0; self.things.append(["locker", (1,), lx, ly])
        for d, (x0, x1, y0, _) in DOORS.items():
            r = ROOMS[room]
            if r[0] <= x0 <= r[2] and y0 in (r[3], r[1] - 12): self.doors[d].lock = False
        self.block()
        for t in self.wake(x, y, 40, 2, "AGAIN?"): self.fade = min(16, self.fade + .5); yield
        self.fade = 16; self.title = ["THE NEXT ONE COSTS DOUBLE", "", 0]; self.target = (lx, ly + 22)
        for i in range(260):
            yield
            if i > 90 and math.hypot(h.x - lx, h.y - ly - 22) < 11: break
        self.title = None; self.things = [["locker", (2,), lx, ly] if t[0] == "locker" and t[2:] == [lx, ly] else t for t in self.things]; h.arm, h.ammo, self.hud_on = "rifle", 0, True; self.dress("MY GEAR"); yield from self.wait(30); self.target = back; self.who += boss            # They wait for him
    def tell(self):
        h = self.hero
        def wait(n):
            for _ in range(n): yield
        def go(x, y, near=9, clear=True, most=700):
            self.target = (x, y)
            for _ in range(most):
                yield
                if math.hypot(h.x - x, h.y - y) < near and not (clear and (self.alive() or self.streams)): return
        def ride(ad, x, y, name):
            gs.sound(self, "ding", h.x)
            self.target = (h.x, h.y); self.fade = 16
            for _ in range(32): self.fade = max(0, self.fade - .5); yield
            self.ride, self.fade = ad, 16; yield from wait(170); self.ride, self.fade = None, 0; h.x, h.y = x, y; self.target = (x, y); self.cx, self.cy = x, y; self.title = [name, "", 0]; self.drops = []
            for _ in range(32): self.fade += .5; yield
            self.fade = 16; yield from wait(40); self.title = None
        def jam():
            """His gun jams until they get him."""
            n = self.deaths; h.jam, h.armour = True, False
            for i in range(1500):
                if i % 70 == 0: gs.sound(self, "clank", h.x, h.y, .6); self.say("CLICK", h.x, h.y - 48, gs.PALE)
                yield
                if self.deaths > n: return
                if not self.streams and not self.alive(): self.stream(("agent",) * 5, 272, THREE + 166, 26, "lift4")
            assert 0, "they can't hit him"
        def feud(title, x, y, see, *sides):
            """The men in black meet the makers' people, and he lets them. sides: (who, x, y, every, door)."""
            yield from go(x, y, 12); self.title = [title, "", 0]; self.stare = see; h.watch = True; h.aim = 2
            for q in sides: self.stream(*q)
            for i in range(420):
                yield
                if i == 90: self.say("AFTER YOU", h.x, h.y - 48, gs.PALE)
                if i == 150: self.title = None
                if i > 150 and len({gs.SIDES.get(a.k) for a in self.alive()}) < 2 and not self.streams: break
            self.title = self.stare = None; h.watch = False; yield from clear()
        def stairs(b, to, name):
            """On foot, from the floor at b to the one at to."""
            yield from go(486, b + 214, 12, False); yield from go(486, b + 150, 9, False); self.target = (486, b + 60)
            for i in range(44): self.fade = max(0, 16 - max(0, i - 12) * .5); yield
            h.x, h.y = 486, to + 84; self.target = (486, to + 84); self.cx, self.cy = 486, to + 100; self.title = [name, "", 0]; self.drops = []; self.fade = 0; yield from wait(20); self.target = (486, to + 150)
            for _ in range(32): self.fade += .5; yield
            self.fade = 16; yield from go(486, to + 224, 12, False); self.title = None
        def dead(lift, b, line):
            """He tries a lift. It doesn't."""
            yield from go(272, b + 214, 10, False); h.aim = 0; self.stuck_lifts.add(lift); gs.sound(self, "clank", 272, b + 176); self.shake = 3; self.spark(272, b + 176, "steel"); self.title = ["OUT OF ORDER", "", 0]; yield from wait(50); self.say(line, h.x, h.y - 48, gs.PALE); yield from wait(60); self.title = None
        def clear(most=2400):
            for _ in range(most):
                yield
                if not self.alive() and not self.streams: break
            if not h.wear or h.who not in gp.SURVIVOR: return
            q = [(math.hypot(t[2] - h.x, t[3] - h.y), t[2], t[3]) for t in self.things if t[0] == "locker" and t[1] == (1,) and t[3] // FLOOR == h.y // FLOOR]
            if q and min(q)[0] < 420:                                                            # To a locker with another coat in it
                _, x, y = min(q); back = self.target; n = self.deaths; yield from go(x, y + 22, 11, True, 500); self.target = back
                if self.deaths == n and math.hypot(h.x - x, h.y - y - 22) < 14: self.things = [["locker", (2,), x, y] if t[0] == "locker" and t[2:] == [x, y] else t for t in self.things]; self.dress("NEW COAT"); yield from wait(20)
        yield from wait(50); self.title = ["ASCLEPIUS HOSPITAL", "", 0, 206]; yield from wait(140); self.title = None
        yield from self.wake(52, 92, 0, 1, "?")
        yield from wait(12); yield from go(82, 78, 12); h.arm = "pole"; self.things = [t for t in self.things if t[0] != "drip"]; self.say("IV STAND", h.x, h.y - 46, gs.GOLD); self.hud_on = True; yield from wait(30)
        self.spawn("i", 164, 100); self.who[-1].climb(0); self.things = [t if t[2] != 164 else ["bed", ("blood",), 164, 92] for t in self.things]; yield from go(126, 124); self.spawn("n", 206, 160); yield from clear()
        yield from go(204, 164); yield from go(204, 216); self.stream(("n", "i"), 60, 240, 40); self.stream(("n",), 420, 262, 30); yield from clear()
        yield from go(374, 210); yield from go(374, 150); yield from go(372, 74, 12); yield from wait(20)              # His things
        h.who = "survivor"; h.wear = 0; h.arm = "rifle"; self.things = [["locker", (2,), 372, 56] if t[:3] == ["locker", (1,), 372] else t for t in self.things]; self.say("MY GEAR", h.x, h.y - 48, gs.GOLD); gs.Fx([gs.soft(("ring", o), 46, 30, (255, 226, 120), ((1, o), (.7, o // 2))) for o in (90, 60, 30)], 5, h.x, h.y, add=1, front=False); yield from wait(50)
        self.alarm = True; self.title = ["ALARM", "", 0]; yield from wait(40); yield from go(374, 160); self.title = None; yield from go(374, 226, 14, False)
        self.stream(("n", "n", "d", "n", "n", "d"), 272, 164, 34, "lift"); yield from clear()                          # The lift
        yield from go(470, 250, 14); self.stream(("i", "n", "i", "n", "i", "n", "i", "n"), 486, 70, 26); yield from clear()   # Down the stairs
        self.target = (300, 236); self.stream(("n", "d", "n", "n", "d", "n"), 128, 330, 26, "lounge"); self.stream(("i",) * 5, 348, 340, 44, "morgue"); yield from clear()
        self.doors["pharmacy"].lock = False; self.block(); yield from go(606, 214); yield from go(606, 150, 10, False); self.stream(("rat",) * 9, 660, 160, 9); yield from clear(); yield from go(606, 128, 12); h.take("pump"); self.title = ["GET A SECOND OPINION", "", 0]; yield from wait(110); self.title = None
        yield from go(606, 160); yield from go(520, 240, 14); self.title = ["THE HEAD SURGEON", "", 0]; self.shake = 5; self.stream(("S",), 578, 340, 1, "theatre"); self.stream(("n", "d"), 540, 340, 60, "theatre"); yield from wait(150); self.title = None; yield from clear()
        # To the exit, which is shut
        self.alarm = False; yield from go(660, 240); yield from go(760, 246, 12, False); self.stream(("n", "n", "i", "d", "n"), 740, 410, 40); self.stream(("lethe", "lyssa"), 980, 220, 60); yield from clear()
        yield from go(878, 110, 12); self.alarm = True; self.shake = 3; self.title = ["LOCKDOWN", "", 0]; yield from wait(100); self.title = ["FIND A KEY CARD", "", 0]; yield from wait(130); self.title = None; self.alarm = False
        yield from go(660, 240, 14, False); self.stream(("rat",) * 7, 486, 80, 9); yield from clear(); yield from go(272, 230, 12); yield from go(272, 166, 8); yield from ride("lethe2", 272, 616, "THE BASEMENT"); self.stuck_lifts.add("lift")
        # The basement, where the makers try their medicines
        self.doors["lift2"].lock = False; self.block(); yield from go(272, 676, 12, False); self.stream(("lethe", "lyssa", "lethe"), 480, 700, 40); yield from clear()
        self.stream(("hound",) * 6, 128, 600, 26, "kennel"); yield from clear()
        yield from go(414, 676, 12); self.stream(("i", "n", "i", "i", "d", "i", "n", "i"), 414, 600, 24, "trials"); self.stream(("i",) * 4, 344, 800, 40, "showers"); yield from clear()
        self.stream(("burner", "burner"), 128, 790, 90, "burner"); self.stream(("rat",) * 8, 60, 700, 9); yield from clear()
        self.doors["lab"].lock = False; self.block(); yield from go(670, 670, 12); yield from go(670, 560, 12, False); self.stream(("d", "d", "lyssa", "d", "lethe", "n"), 760, 610, 34); yield from clear()
        yield from go(670, 676, 12); yield from feud("WHOSE BASEMENT IS THIS", 490, 690, (600, 690, 1.0), (("lyssa", "lethe", "lyssa", "lethe", "lyssa"), 574, 800, 30, "store"), (("agent",) * 4, 670, 590, 34, "lab"))
        # The board of directors
        yield from go(860, 690, 12); self.title = ["THE BOARD WILL SEE YOU", "", 0]; self.stream(("b", "b", "lethe", "b", "b", "lyssa", "b"), 908, 600, 26, "board"); yield from wait(120); self.title = None; yield from clear()
        # What they keep in the vault
        self.title = ["PATIENT ZERO", "", 0]; self.shake = 6; self.stream(("S", "n", "n", "S"), 864, 810, 130, "vault"); yield from wait(150); self.title = None; yield from clear()
        yield from go(864, 700, 12); yield from go(864, 800, 12); self.say("KEY CARD", h.x, h.y - 48, gs.GOLD); gs.Fx([gs.soft(("ring", o), 46, 30, (255, 226, 120), ((1, o), (.7, o // 2))) for o in (90, 60, 30)], 5, h.x, h.y, add=1, front=False); yield from wait(50)
        self.title = ["VALID ON FLOOR THREE ONLY", "", 0]; yield from wait(130); self.title = None
        self.alarm = True; yield from go(864, 700, 12, False); self.stream(("i", "n", "i", "n", "d", "i"), 990, 690, 22); yield from clear(); yield from go(500, 700, 14, False); self.stream(("hound",) * 4, 60, 690, 24); yield from clear()
        self.alarm = False; yield from dead("lift2", FLOOR, "TYPICAL"); yield from stairs(FLOOR, TWO, "FLOOR TWO")
        # The second floor: money, soup
        self.stream(("n", "i", "d", "n", "i"), 850, TWO + 240, 26); yield from clear(); yield from feud("AUDIT", 580, TWO + 240, (720, TWO + 230, 1.0), (("lethe", "lyssa", "lethe", "lyssa", "lethe"), 668, TWO + 140, 28, "billing"), (("agent",) * 4, 908, TWO + 140, 26, "waiting")); self.title = ["YOUR BILL IS READY", "", 0]; yield from go(668, TWO + 146, 10); yield from wait(60); self.title = None; yield from go(668, TWO + 226, 10)
        h.arm == "pump" or h.take("pump"); yield from go(880, TWO + 240, 12, False); self.title = ["NOW SERVING EVERYBODY", "", 0]; self.stream(("i", "n", "i", "i", "n", "i", "i", "n", "i", "i"), 908, TWO + 164, 20, "waiting"); yield from wait(120); self.title = None; yield from clear(); yield from go(908, TWO + 122, 10); yield from wait(50); yield from go(908, TWO + 226, 10)
        # The nursery: eight cribs, eight mobiles of pills, and nobody. Nothing jumps out
        yield from go(374, TWO + 232, 12); self.title = ["PLEASE DO NOT WAKE THEM", "", 0]; self.doors["nursery"].lock = False; self.block(); self.stare = (374, TWO + 120, 1.6); yield from go(374, TWO + 166, 9, False); yield from wait(150); self.title = None
        yield from go(374, TWO + 122, 9, False); yield from wait(90); self.say("HELLO", h.x, h.y - 48, gs.PALE); yield from wait(200); self.say("NOBODY", h.x, h.y - 48, gs.PALE); yield from wait(110)
        yield from go(374, TWO + 232, 12, False); self.stare = None; self.stream(("n", "n", "n", "n"), 480, TWO + 100, 30); yield from wait(70); q = [a for a in self.who if a.hp > 0]; q and self.say("SHHH", q[0].x, q[0].y - 48, gs.PALE); yield from clear(); yield from go(330, TWO + 244, 12)
        self.doors["canteen"].lock = False; self.block(); yield from go(228, TWO + 244, 12); yield from go(228, TWO + 330, 12, False); self.title = ["SOUP OF THE DAY IS YOU", "", 0]; self.stream(("c",) * 5, 60, TWO + 416, 24); self.stream(("c",) * 4, 400, TWO + 370, 34); self.stream(("i", "n"), 60, TWO + 340, 90)
        yield from wait(140)
        self.title = None; yield from clear()
        yield from go(228, TWO + 240, 12, False); self.stream(("rat",) * 8, 480, TWO + 100, 9); yield from clear()
        self.doors["lift3"].lock = False; self.block(); yield from go(272, TWO + 214, 10); yield from go(272, TWO + 166, 8); self.say("IT WORKS", h.x, h.y - 48, gs.GOLD); yield from wait(30); yield from ride("lyssa2", 272, THREE + 168, "FLOOR THREE")
        # The third floor: those who sell it, and the view
        self.doors["lift4"].lock = False; self.block(); yield from go(272, THREE + 230, 12, False); self.stream(("i",) * 7, 128, THREE + 150, 22, "cells"); self.stream(("hound",) * 3, 980, THREE + 262, 40); yield from clear()
        # The X-ray room: whoever is in it is bones, and what they have swallowed
        yield from go(344, THREE + 240, 12); self.doors["xray"].lock = False; self.block(); yield from go(344, THREE + 316, 10, False); self.title = ["HOLD YOUR BREATH", "", 0]; yield from go(356, THREE + 386, 10, False); h.aim = 4; yield from wait(40)
        self.beam = self.t; self.shake = 2; yield from wait(80); self.title = None; self.say("SO THAT IS WHERE IT WENT", h.x, h.y - 50, gs.PALE); yield from wait(90)
        self.stream(("n", "d", "agent", "n", "i", "agent", "d", "n"), 344, THREE + 250, 26, "xray"); h.watch = True
        for i in range(330):                                                                     # He lets them come in, to be looked at
            yield
            if sum(self.beamed(a) for a in self.alive()) > 4 or h.wear > 1: break
        h.watch = False; yield from clear(); yield from wait(60); yield from go(344, THREE + 240, 12, False); self.beam = None
        self.title = ["MEET MARKETING", "", 0]; yield from go(560, THREE + 240, 12); yield from feud("HOSTILE TAKEOVER", 540, THREE + 244, (670, THREE + 236, 1.0), (("b", "b", "lethe", "b", "lyssa", "b", "b"), 614, THREE + 150, 24, "market"), (("agent",) * 5, 728, THREE + 350, 22, "donors"))
        yield from go(728, THREE + 236, 12); self.stream(("n", "d", "n", "i", "n", "d"), 728, THREE + 350, 26, "donors"); yield from clear()
        self.doors["director"].lock = False; self.block(); yield from go(864, THREE + 226, 10); yield from go(864, THREE + 160, 10, False); self.title = ["THE DIRECTOR", "", 0]; self.shake = 5; self.stream(("D",), 960, THREE + 96, 1); h.watch = True
        for i in range(420):                                                                     # He hears him out: one stamp
            yield
            if i == 150: self.title = None
            if any(a.look == "director" and a.act == "attack" and a.c > 9 for a in self.who): break
        self.title = None; h.watch = False; h.take("rocket"); self.stream(("b", "b", "b"), 760, THREE + 110, 70); yield from clear()
        yield from go(790, THREE + 130, 12); yield from go(772, THREE + 72, 10); h.aim = 0; self.stare = (800, THREE + 60, 2.0); self.blast = self.t + 130; yield from wait(150); self.say("NICE VIEW", h.x + 42, h.y - 16, gs.PALE); yield from wait(120); self.stare = None
        self.title = ["PARKING VALIDATED", "", 0]; yield from wait(120); self.title = None; yield from go(864, THREE + 160, 12); yield from go(864, THREE + 226, 10)
        self.stream(("n", "i", "n", "i"), 486, THREE + 110, 24); yield from clear(); yield from dead("lift4", THREE, "OF COURSE")
        yield from go(400, THREE + 236, 12); self.title = ["THIS NEVER HAPPENED", "", 0]; h.jam = True; self.stream(("agent",) * 5, 272, THREE + 166, 26, "lift4"); yield from wait(130); self.title = None
        yield from jam(); yield from go(128, THREE + 236, 12); self.title = ["THIS NEVER HAPPENED EITHER", "", 0]; self.stream(("agent",) * 5, 272, THREE + 166, 26, "lift4"); yield from wait(130); self.title = None; yield from clear(); yield from stairs(THREE, 0, "ALL THE WAY DOWN")
        # Out
        self.stream(("n", "i", "d", "n"), 640, 240, 30); yield from clear(); yield from go(660, 240); yield from go(760, 246, 12, False)
        yield from feud("VISITING HOURS ARE OVER", 750, 246, (860, 290, 1.0), (("lethe", "lyssa", "lethe", "lyssa"), 980, 220, 30), (("agent",) * 4, 760, 400, 30), (("n", "i", "n"), 990, 400, 60))
        # The Head Nurse
        yield from go(790, 220, 14); g = Giant(self, 900, 290); self.who.append(g); self.say("TIME FOR YOUR SHOT", 900, 236, gs.PALE); yield from wait(60); self.title = ["THE HEAD NURSE", "", 0]; yield from wait(150); self.title = None; yield from clear(); yield from wait(190)
        d = self.doors["exit"]; d.lock = False; self.block(); yield from go(878, 110, 12); self.title = ["LEVEL 1 CLEAR", "", 0]; yield from wait(110); self.title = None; yield from self.discharge(); self.target = (878, 40); yield from go(878, 40, 8); h.aim = 4; self.say("BREEZY", h.x, h.y - 48, gs.PALE); yield from wait(110); self.gone_out = True
        while True: yield
    TALK = {"cook": ("NEEDS SALT", "FRESH MEAT", "TASTE THIS", "MORE LEG"), "suit": ("SYNERGY", "CIRCLE BACK", "TOUCH BASE", "BIG WIN", "GOING FORWARD", "NO BUDGET"), "director": ("DENIED", "YOU ARE FIRED", "SEE MY LAWYER", "TIME IS MONEY")}
    def story(self):
        h = self.hero
        if self.t % 53 == 0 and self.bill is None and not self.ride:                             # Somebody has something to say
            q = [a for a in self.alive() if a.act != "climb" and getattr(a, "pop", None) is None and a.look.rstrip("2") in self.TALK and self.shown(a)]
            if q: a = q[self.t // 53 % len(q)]; n = self.TALK[a.look.rstrip("2")]; self.say(n[self.t // 53 % len(n)], a.x, a.y - (76 if a.k == "brute" else 58), gs.PALE)
        for k, c, lines in (("lethe", gs.PALE, ("WHO AM I", "NICE CEILING", "IS IT TUESDAY", "I HAD A HAT", "WHERE ARE MY LEGS")), ("lyssa", gs.HOT, ("GRRR", "BITE", "WOOF", "MINE", "MORE"))):
            if h.drug[k] > 0 and h.drug[k] % 66 == 30: self.say(lines[h.drug[k] // 66 % 5], h.x, h.y - (50 if k == "lethe" else 58), c)
        if h.mode == "die" and not self.dying: self.dying = self.death()
        if self.dying:
            if next(self.dying, 1): self.dying = None
        else: next(self.tale)
        [f() for t, f in self.later if t == self.t]; self.later = [q for q in self.later if q[0] > self.t]
        if self.print: self.print[1] += 1; self.print = self.print if self.print[1] < 280 else None
        if self.beam is not None and (self.t - self.beam) % 110 == 0 and h.y > THREE: gs.sound(self, "buzz", 344, THREE + 364)
        if self.title: self.title[2] += 1; self.title[1] = self.title[0][:self.title[2] // 4]
        for s in self.streams[:]:
            who, x, y, every, wait, door = s; s[4] -= 1
            if door: self.doors[door].hold = 60
            if s[4] <= 0 and who: self.spawn(who.pop(0), x + gs.rnd.uniform(-8, 8), y + gs.rnd.uniform(-4, 4)); s[4] = every
            if not who: self.streams.remove(s)
        for d in self.doors.values(): d.step()
        for n in self.dark:
            x0, y0, x1, y1, _ = ROOMS[n]; inside = x0 - 2 < h.x < x1 + 2 and y0 - 2 < h.y < y1 + (8 if n != "corridor" else 2); self.dark[n] = max(0, self.dark[n] - .06) if inside or n in self.shine or n == "lift" and self.doors["lift"].f > 0 or n == "corridor" and self.doors["ward"].f > .5 else self.dark[n]
        self.flicker = 16 if self.t % 230 > 9 or self.alarm or self.bill is not None else (11, 15, 9)[self.t // 3 % 3]
        for i, t in enumerate(self.things):
            if t[0] == "monitor" and t[1] != (4,): t[1] = (self.t // 9 % 4,)
            if t[0] == "tv": q = self.t + 47 * i; t[1] = (6 if q % 130 < 12 else q // 130 % 6,)                # Snow between two channels
        self.flicker = min(self.flicker, int(self.fade))
        for n in sorted(self.stuck_lifts):
            x0, x1, y0, _ = DOORS[n]
            if gs.rnd.random() < .014 and abs(h.x - x0) < 170 and 0 < h.y - y0 < 110: self.spark(x0 + gs.rnd.uniform(2, 28), y0 - 8, "steel")
    def front(self):
        q = [(y, lambda n=n, a=a, x=x, y=y: put(n, ((self.t // 9 + x) % 8,) if n == "crib" else a, x, y)) for n, a, x, y in self.things if n != "screen"] + [(150.5, lambda: put("screen", (), 900, 141, 19))] + [(d.y0 + 11.9, d.show) for d in self.doors.values()] + [(DOORS[n][2] + 12.05, lambda n=n: gs.draw(gs.A.get("order", order, 15, 17, None, True), 272, DOORS[n][2] + 1)) for n in sorted(self.stuck_lifts)] + [(y + .1, lambda n=n, x=x, y=y: gs.draw(gs.A.get(("poster", n, tidy(x, y)), lambda: poster(n, tidy(x, y)), poster(n).width / 4, 24, None, True), x, y - 1)) for n, x, y in POSTERS] + [(y + .06, lambda t=t, x=x, y=y: gs.draw(gs.A.get(("plate", t, tidy(x, y)), lambda: picture("plate", t, *["clean"] * tidy(x, y)), thing_w(t) / 4, 22, None, True), x, y - 1)) for x, y, t, m in SIGNS if GAME and t] + ([(77, lambda: put("drip", (), 82, 77))] if self.hero.arm == "pole" and not self.hud_on or self.hero.mode != "act" or self.hero.arm == "bare" else [])
        for i, (x0, x1, y0) in enumerate(ACROSS):
            if any(w[2] == y0 + 12 for w in WINDOWS) and self.hero.y // FLOOR == y0 // FLOOR: q.append((y0 + 11.8, lambda y0=y0: self.outside(y0)))
            for a in range(x0, x1, 400): b = min(x1, a + 400); q.append((y0 + 12, lambda i=i, a=a, b=b, y0=y0: gs.draw(gs.A.get(("across", i, a), lambda: across(x0, x1, y0, a, b, i), 0, WALL + 12, None, True), a, y0 + 12)))
        for i, (x0, y0, y1, end) in enumerate(DOWN): q.append((y1 + (.1 if end else -12), lambda i=i, x0=x0, y0=y0, y1=y1, end=end: gs.draw(gs.A.get(("down", i), lambda: down(y0, y1, end), 0, 0, None, True), x0, y0 - WALL)))
        return q
    blast = -99                                                                                 # When something large goes up in the city
    def heat(self, i): return (0, 1, 2, 1, 2, 0, 1)[(self.t // 5 + 3 * i) % 7]
    def outside(self, y0):
        """Behind a wall with windows: the city goes by half as fast as the wall, and its fires flicker."""
        cx = self.view()[1]; at = max(0, .3 * (cx - 80)) if y0 < FLOOR else .45 * (cx - LW / 2) - 256
        for k in range(1 if y0 < FLOOR else 3):
            x = at + 512 * k; gs.draw(gs.A.get("city", city, 0, 0, None, True), x, y0 - WALL + 15)
            for i, (u, v) in enumerate(FIRES):
                if not any(foot == y0 + 12 and abs(x + u - wx) < w / 2 + 9 for wx, w, foot in WINDOWS): continue
                o = (40, 70, 100)[self.heat(i)]; gs.draw(gs.soft(("cityfire", o), 32, 24, (255, 120, 40), ((1, o // 3), (.6, o))), x + u, y0 - WALL + 15 + v, 1)
        n = self.t - self.blast
        if 0 <= n < 40: o = (200, 150, 90, 40)[n // 10]; gs.draw(gs.soft(("skyfire", o), 80 + o // 4, 60, (255, 120, 40), ((1, o // 3), (.6, o))), self.hero.x + 20, y0 - 8, 1); self.shake = max(self.shake, 3 * (n < 12))
    def show(self):
        if self.bill is not None:
            for i, (text, n, k) in enumerate(self.bill):
                y = 20 if not i else 218 if n == "" else 172 if text == "TOTAL" else 190 if text == "YOUR SCORE" else 27 + 14 * i; c = gs.GOLD if text == "TOTAL" else gs.PALE; t = text[:k].rstrip(); pad = len(t) - len(t.lstrip()); t = t.lstrip()
                if text == "TOTAL": gs.bar(1, 1, 280, 20, 160, gs.PALE[1])
                t and big(t, 160 if y == 218 else 20 + 8 * pad + 4 * len(t), y, c)
                if k == 99 and n and n != " ": n = f"{n:,}" if type(n) is int else n; [big(q, 300 - 8 * (len(n) - j) + 4, y, gs.GOLD if i else c) for j, q in enumerate(n) if q != " "] if text.strip() == "YOUR SCORE" else big(n, 300 - 4 * len(n), y, gs.GOLD if i else c)
            return
        if self.ride:                                                                            # In the lift: a word from those who pay for it
            n = self.ride; gs.draw(gs.A.get(("ride", n), lambda: poster(n).resize((poster(n).width * 2, 88), Image.NEAREST), poster(n).width / 2, 22, None, True), 160, 112, 0, 1); gs.words("THIS RIDE IS BROUGHT TO YOU BY", 160, 72, gs.PALE, 1); return
        for i, (x, y, x1, y1) in enumerate(TILES): gs.draw(gs.A.get(("floor", i), lambda: GROUND.crop((2 * x, 2 * y, 2 * x1, 2 * y1)).convert("RGBA"), 0, 0, None, True), x, y)
        for i, (x, w, foot) in enumerate(WINDOWS):                                               # The fire's light on the floor
            if foot // FLOOR == self.hero.y // FLOOR: o = (26, 34, 44)[self.heat(i)]; gs.draw(gs.soft(("firelight", o), 84, 56, (255, 120, 40), ((1, o // 3), (.7, o * 2 // 3), (.4, o))), x, foot + 29, 1)
        if self.hero.mode != "act": gs.draw(gs.soft("screenlight", 70, 40, (90, 230, 120), ((1, 12), (.7, 22), (.4, 34))), 84, 74, 1) if self.t // 9 % 4 < 2 else None
        super().show()
    def above(self):
        if self.bill is not None: return
        for n, f in self.dark.items():
            if f > .05: x0, y0, x1, y1, _ = ROOMS[n]; o = 238 if f > .8 else 170 if f > .4 else 80; [gs.draw(gs.A.get(("dark", min(400, x1 - x), y1 - y0, o), lambda: Image.new("RGBA", (2 * min(400, x1 - x), 2 * (y1 - y0)), (6, 6, 10, o)), 0, 0, None, True), x, y0 - WALL) for x in range(x0, x1, 400)]
        if self.alarm:
            for i, x in enumerate((90, 316, 530, 660)): o = (10, 26, 44, 26)[(self.t // 8 + i) % 4]; gs.draw(gs.soft(("alarm", o), 130, 74, (255, 40, 30), ((1, o // 3), (.7, o * 2 // 3), (.4, o))), x, 226 + FLOOR * int(self.hero.y // FLOOR), 1)
        if self.title: t = self.title[1]; t and big(t, 160, (self.title + [60])[3])
    def hud(self):
        if not self.hud_on: return
        super().hud(); h = self.hero; x = 306
        for k, n in (("lyssa", "tail"), ("lethe", h.holds)):                                     # What he still suffers from, and how long
            if h.side[k] > 0: gs.draw(gs.icon(n), x, 200, 0, 1); gs.bar(h.side[k], min(540, 300 + 80 * (h.dose[k] - 1)), 18, x - 9, 210, (214, 58, 44)); x -= 24
        if self.print: gs.words(self.print[0], 160, 208, gs.PALE, 1)
    def mood(self):
        """The waiting room music follows him everywhere, and it is loudest in the lift. From the alarm on it falls apart, a little more each floor."""
        d = self.hero.drug; much = lambda k: 0 if d[k] <= 0 or self.ride or self.bill is not None else max(0, min(1, (gd.UPGRADES[k] - d[k]) / 40, d[k] / 60))
        return much("lethe"), much("lyssa"), 0 if self.ride or self.bill is not None else max(0, min(.9, (self.t - 1460) / 23000)), .95 if self.ride or self.bill is not None else .6
    def trip(self):
        """Lethe: the colours drift, and the building sways and stretches like jelly. Lyssa: all red, and it beats like a heart."""
        d = self.hero.drug; t = self.t; out = [1, 1, 1, 1, 1, 0]
        if self.ride or self.bill is not None: return None
        if self.beamed(self.hero): return .42, .8, 1.35, 1, 1, 0                                      # As on a film
        def much(k): left = d[k]; return 0 if left <= 0 else min(1, (gd.UPGRADES[k] - left) / 40, left / 60)
        s = much("lethe")
        if s > 0:
            for i in range(3): out[i] *= 1 + s * (.42 * math.sin(t / 26 + 2.1 * i) - .06)
            out[3] *= 1 + s * (.07 + .07 * math.sin(t / 19)); out[4] *= 1 + s * (.07 - .07 * math.sin(t / 19)); out[5] += .11 * s * math.sin(t / 31)
        s = much("lyssa")
        if s > 0:
            q = t % 44; beat = max(0, 1 - q / 9) + .7 * max(0, 1 - abs(q - 13) / 7)
            for i, k in enumerate((.55 + .4 * beat, -.5, -.6)): out[i] *= 1 + s * k
            out[3] *= 1 + .06 * s * beat; out[4] *= 1 + .06 * s * beat
        return tuple(out) if out != [1, 1, 1, 1, 1, 0] else None
def down(y0, y1, end):
    a = np.zeros((2 * (y1 - y0) + (2 * WALL if end else 0), 24, 3), np.uint8); a[:] = TOP[1]; a[:, :2] = TOP[2]; a[:, -2:] = TOP[0]
    if end: a[2 * (y1 - y0):] = wall_face(24)
    return rgba(a)
def big(text, x, y, c2=None):
    def make():
        q = Image.new("RGBA", (4 * len(text) + 1, 7))
        for i, c in enumerate(text):
            if c != " ": q.alpha_composite(gs.small(c, *(c2 or gs.PALE)), (4 * i, 0))
        return q.resize((q.width * 2, q.height * 2), Image.NEAREST)
    gs.draw(gs.A.get(("big", text, c2 or gs.PALE), make, 4 * len(text), 7), x, y, 0, 1)

GROUND = floor(); TILES = [(x, y + (42 if y in (TWO, THREE) or y == 0 and x < 600 else 0), min(LW, x + 208), y + 224) for y in range(0, LH, 224) for x in range(0, LW, 208)]      # Not behind the walls with windows
gd.GUNS["bare"] = (30, 0, 0, 0); gd.ART["bare"] = gd.ART["pole"]
gs.LEVEL, gs.GROUND = Hospital, False

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); GROUND.save(f"{out}/map.png")
