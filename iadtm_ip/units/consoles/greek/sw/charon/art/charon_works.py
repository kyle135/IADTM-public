#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Level 3 of Charon, ONE OVERHEAD WAY, its first floor: charon_works.py <out directory> draws it whole.

One building for all five makers. From left to right: the loading dock, where everybody's boxes come from the same lorry; the
line, on which each maker's product is the next one's raw material; and a lift, whose directory has a floor for the owners.
What moves has its own picture: both belts, what lies on the upper one, a machine that has been stopped, and the lift's doors.

All is in dots, two to a unit of the map; the sheet is W by H of them, with the means of charon_street.py."""
import math, os, sys
os.environ.setdefault("HI", "2")
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import charon_street as st
W, H, WALL, X, Y = st.W, st.H, st.WALL, st.X, st.Y; s = st
NAMES = ("LETHE", "LYSSA", "ATE", "KER", "ARA"); INK = ((196, 40, 44), (44, 160, 148), (240, 112, 24), (214, 196, 40), (128, 84, 120))
WHY = (("PAIN", "STAYS IN BED"), ("BED", "BITES"), ("BITING", "ON FIRE"), ("FIRE", "DEATH, MOSTLY"), ("WALKING DEAD", "NO SLEEP"))
LINE, LIFT = 590, 1800                                # Where the dock ends, and the line
FIRST, EACH, WIDE, TOP = 640, 232, 128, 128           # The machines: the first one's left edge, from one to the next, how wide, and where their tops are
SLAT, LONG = 26, 1170                                 # The belts: from slat to slat, and how long
UPPER, LOWER = (610, WALL - 2, 48), (640, 556, 50)    # Left end, top, and how deep what one can stand on is
DOORS = 1838, 1958, 140                               # The lift's: from x to x, and their top
COLORS = 170
def at(i): return FIRST + EACH * i
def box(x0, y0, x1, y1): return (X >= x0) & (X < x1) & (Y >= y0) & (Y < y1)
def fill(q, c, h=None, t=4): s.col[q] = (np.array(c, float) + (s.fine * t + s.big * t * .7)[..., None])[q]; s.own[q] = 0; s.hgt[q] = s.hgt[q] if h is None else h
def glow(q, c): s.own[q] = c; s.col[q] = 0
def say(x, y, text, size, c, lit=0.0, worn=True, face="DejaVuSansCondensed-Bold.ttf"):
    """Painted on, in the middle of x; lit: how much it shines by itself."""
    im = Image.new("L", (W, H)); g = ImageDraw.Draw(im); f = ImageFont.truetype(face, size); g.text((x - g.textlength(text, f) / 2, y), text, 255, f); a = np.asarray(im) / 255.0
    if lit: s.own[:] += (a * lit)[..., None] * np.array(c) + (s.blur(a, 4) * .5 * lit)[..., None] * np.array(c)
    else: s.mix(a * (s.step(s.fine * .5 + s.mid * .6, -1.5, .1) if worn else 1), c, .9)
def tube(x, y=26, w=86, on=1.0, c=(.95, 1.1, 1.0)):
    fill(box(x - w / 2 - 4, y - 4, x + w / 2 + 4, y + 2), (88, 92, 94), 1)
    if on: glow(box(x - w / 2, y + 2, x + w / 2, y + 5), np.array((226, 240, 226)) * on); s.lamps += [(x, 200, 150, .34 * on, c), (x, 460, 210, .62 * on, c)]
    else: fill(box(x - w / 2, y + 2, x + w / 2, y + 5), (52, 54, 58))

def floors():
    c = np.array((74, 74, 76)) + (s.big * 7 + s.fine * 2.5 + s.mid * 2.5)[..., None]; m = Y >= WALL; s.col[m] = c[m]; s.hgt[m] = (s.fine * .25 + s.big * .3)[m]                 # Poured concrete, ground smooth and driven over
    j = m & (X < LIFT) & ((np.abs((X - 40) % 260) < 1.2) | (np.abs((Y - WALL) % 124) < 1.2)); s.mix(j, (30, 30, 33), .8); s.hgt[j] -= 1.5; e, _ = s.cells(120, 7, (WALL - 20, H + 20)); k = m * (X < LIFT) * (1 - s.step(e, .5, 1.8)) * s.step(s.noise(40), .5, 1.1); s.mix(k, (24, 24, 27), .85); s.hgt[:] -= k * 2
    s.mix(m * (X < LIFT) * s.step(s.noise(9) + s.noise(30), 1.9, 2.9), (26, 24, 26), .75); p = m * (X < LIFT) * s.step(s.big + s.noise(14) * .4, 1.15, 1.4); s.wet[:] = np.maximum(s.wet, p * .9); s.mix(p, (30, 33, 40), .6)
    for y in (404, 640):                                                                                     # Yellow and black, mostly worn away
        q = (np.abs(Y - y) < 7) & (X > 20) & (X < LIFT - 30); s.mix(q * s.step(s.fine * .6 + s.mid + s.big * .4, -1.0, .3) * (((X + Y) % 36) < 18), (176, 138, 44), .8); s.mix(q * (((X + Y) % 36) >= 18) * s.step(s.fine + s.mid, -1, .5), (28, 27, 28), .7)
    for x in (118, 292, 466): say(x, 560, str(1 + (x - 118) // 174), 66, (164, 158, 142))
    q = m & (X >= LIFT); v = np.abs(s.noise(26) + s.noise(7) * .35); c = np.array((108, 102, 96)) + (s.big * 5)[..., None]; s.col[q] = c[q]; s.mix(q * (1 - s.step(v, .02, .12)), (64, 56, 54), .7); s.mix(q & ((X % 64 < 1.3) | (Y % 42 < 1.3)), (48, 44, 42), .9); s.hgt[q] = 0; s.wet[q] = .34                      # Marble, polished

def dock():
    m = s.wall(0, LINE, "stone", np.zeros(W), (92, 92, 90)); s.mix(m & (Y > 250), (58, 66, 62), .5); say(285, 62, "ONE OVERHEAD WAY", 40, (186, 178, 158))
    for i, x in enumerate((30, 204, 378)):
        if i == 1:                                    # Open: rain, and a truck that is being unloaded
            q = m & box(x, 138, x + 158, WALL); glow(q, (20, 24, 36)); s.hgt[q] = 0; s.own[q & ((X * 1.0 + Y * .35) % 23 < 1.1) & (s.noise(5, 30) > .3)] = (70, 80, 100)
            t = box(x + 20, 164, x + 138, WALL); fill(t, (64, 66, 70), 1); t = box(x + 27, 171, x + 131, WALL - 14); glow(t, (34, 30, 28)); r = np.random.default_rng(2)
            for cx in range(4):
                for cy in range(3 if cx != 2 else 2): b = box(x + 29 + 25 * cx, WALL - 40 - 27 * cy, x + 52 + 25 * cx, WALL - 15 - 27 * cy); glow(b, np.array(INK[(cx + 2 * cy) % 5]) * .5); glow(b & ((Y - WALL + 27 + 27 * cy) ** 2 < 14), (132, 126, 108))
            s.lamps.append((x + 79, 400, 90, .35, (.7, .85, 1.2)))
            f = m & (((np.abs(X - x) < 4) | (np.abs(X - x - 158) < 4)) & (Y > 134) | (np.abs(Y - 136) < 5) & (X > x) & (X < x + 158)); fill(f, (60, 60, 62), 2)
        else: s.shutter(m, x, x + 158, 138, i == 2)
        for d in range(-4, WALL - 138, 24): s.mix(m & ((np.abs(X - x + 9) < 4) | (np.abs(X - x - 167) < 4)) & (Y >= 138 + d) & (Y < 150 + d), (182, 142, 44), .8)
    for i, n in enumerate(NAMES): q = box(545, 170 + 22 * i, 566, 186 + 22 * i); fill(q, (132, 108, 56), 2); s.mix(box(548, 173 + 22 * i, 563, 176 + 22 * i), INK[i], .9); s.mix(box(548, 179 + 22 * i, 560, 181 + 22 * i), (50, 40, 26), .9)                      # Five brass plates
    q = box(552, 284, 560, 292); fill(q, (150, 40, 32), 3)                                                   # And one bell

def line():
    m = s.wall(LINE, LIFT, "brick", np.zeros(W), (74, 58, 54)); s.mix(m, (34, 36, 40), .3)
    for y, r in ((40, 7), (56, 4)): q = m & (np.abs(Y - y) < r); fill(q, (74, 76, 78)); s.hgt[q] = (np.sqrt(np.clip(1 - ((Y - y) / r) ** 2, 0, 1)) * r * .8)[q]; s.mix(q * s.step(s.noise(9), .6, 1.6), (96, 54, 32), .8)
    for i, n in enumerate(NAMES):
        x = at(i); w = WIDE; c = np.array(INK[i], float); q = box(x, 128, x + w, WALL); fill(q, (70, 76, 78), 1, 3); s.mix(q * s.step(s.noise(8) + s.noise(22), 1.3, 2.4), (92, 54, 34), .8)
        for a in (x + 4, x + w - 5): s.mix(q & (np.abs(X - a) < 1.5) & (Y % 16 < 4), (128, 132, 132), .9)
        b = box(x, 128, x + w, 154); fill(b, c * .42, 2); say(x + w / 2, 128, n, 22, np.clip(c * 1.25 + 20, 0, 255), .85)
        g = box(x + 12, 164, x + 74, 262); fill(box(x + 8, 160, x + 78, 266), (44, 48, 50), 3); v = (Y - 164) / 98; lv = .24 + .06 * i; n2 = s.noise(6); glow(g, (16, 18, 22)); f = g & (v > lv + .01 * np.sin(X * .3)); s.own[f] = (np.clip(.55 + .25 * n2 * .5 + .25 * (1 - v), .2, 1.2)[..., None] * c * .8)[f]      # What they are made of
        r = np.random.default_rng(i); [s.own.__setitem__(f & (np.hypot(X - r.uniform(x + 14, x + 72), Y - r.uniform(200, 258)) < r.uniform(1.5, 3.5)), c * 1.05 + 40) for _ in range(16)]; s.own[g & (np.abs(X - x - 22 - (Y - 164) * .1) < 3)] += 26
        if i in (0, 3): px, py = x + 44, 214; s.own[g & ((np.hypot(X - px, Y - py) < 7) | (np.abs(X - px) < 9 - (Y > py + 30) * 3) & (Y > py + 7) & (Y < py + 42))] *= .28                # Somebody is in two of them
        s.lamps.append((x + 42, 372, 78, .6, tuple(c / 170)))
        d = box(x + 84, 166, x + 122, 262); fill(d, (52, 56, 58), 1)
        for k in range(3): ok = not (i == 2 and k); q = np.hypot(X - x - 103, Y - 180 - 24 * k); fill(q < 10, (28, 30, 32), 2); glow(q < 8, (196, 196, 176)); t = (.4 + i * .5 + k * 1.3) if ok else -.5; s.own[(q < 7) & (np.abs((X - x - 103) * math.sin(t) + (Y - 180 - 24 * k) * math.cos(t)) < .9) & ((X - x - 103) * math.cos(t) - (Y - 180 - 24 * k) * math.sin(t) > -1)] = (150, 24, 18)
        glow(np.hypot(X - x - 103, Y - 252) < 5, (80, 220, 90) if i in (0, 1, 4) else (240, 50, 30))
        h = box(x + 6, 276, x + w - 6, WALL); fill(h, (12, 12, 14), 0, 1); h = h & (X % 14 < 11) & (Y < 300); fill(h, (54, 52, 50), 1)                # Rubber strips over the hole that the belt goes through
        say(x + w / 2, 97, "FOR " + WHY[i][0], 12, (206, 200, 182), worn=False); say(x + w / 2, 111, "CAUSES " + WHY[i][1], 11, (206, 140, 92), worn=False)
    x = at(2); n = s.noise(4) * 1.4
    f = np.clip(1.25 - np.hypot((X - x - 100) / 40, (Y - 268) / 76) + n * .16, 0, 1) * (Y < WALL + 6) * (Y > 140); s.own += (f[..., None] * (250, 118, 34) + (f[..., None] ** 3) * (0, 100, 70)) * .9; s.fires += [(x + 100, 250, 85, .8), (x + 100, 400, 130, 1.0)]; s.mix(m * (1 - s.step(np.abs(X - x - 100), 16, 58)) * (Y < 190), (12, 11, 12), .75)
    for y, d in ((84, -1),):                          # The way back: from Ara to Lethe, over everybody's head
        q = m & (Y >= y) & (Y < y + 10); fill(q, (46, 48, 52), 2); s.mix(q & ((X % 22) < 2), (96, 98, 100), .9); r = np.random.default_rng(8)
        for bx in range(LINE + 14, LIFT - 30, 74): bx += int(r.integers(-9, 9)); i = int(r.integers(5)); b = box(bx, y - 20, bx + 24, y); fill(b, np.array((112, 86, 54)) * .9, 2); s.mix(b & (np.abs(Y - y + 10) < 3.5), INK[i], .9)
        [fill(box(a, 0, a + 3, y), (52, 54, 58), 1) for a in range(LINE + 60, LIFT, 190)]

def belts():
    """The bare frames of both: what lies on them is moved by the game."""
    for x, y, d in (UPPER, LOWER):
        q = box(x, y, x + LONG, y + d); fill(q, (34, 35, 39), 0, 2); s.wet[q] = 0
        q = box(x - 6, y + d, x + LONG + 6, y + d + 15); fill(q, (78, 82, 84), 0); s.mix(q & (np.abs(Y - y - d - 2) < 2), (150, 152, 150), .8); s.mix(q & (np.hypot((X % 30) - 15, Y - y - d - 9) < 4), (34, 36, 40), .9); q = box(x - 6, y + d + 15, x + LONG + 6, y + d + 32); s.mix(q * (1 - (Y - y - d - 15) / 17), (14, 14, 17), .8)
        if y > WALL: fill(box(x - 6, y - 5, x + LONG + 6, y), (92, 96, 98), 1)
def between():
    """On the wall between two machines."""
    for i in range(4):
        x = at(i) + WIDE + 52
        if i == 1: fill(box(x - 38, 150, x + 38, 236), (168, 164, 150), 1, 3); say(x, 156, "DAYS SINCE", 11, (44, 44, 48), worn=False); say(x, 168, "THE LAST CURE", 9, (44, 44, 48), worn=False); fill(box(x - 20, 184, x + 20, 228), (18, 18, 20), 1); say(x, 181, "0", 38, (236, 60, 40), .9)
        elif i == 2: fill(box(x - 34, 160, x + 34, 262), (62, 72, 70), 2); s.mix(box(x - 1, 160, x + 1, 262), (26, 30, 30), .9); [s.mix(box(x + k - 9, 172 + 5 * j, x + k + 9, 174 + 5 * j), (28, 32, 32), .9) for k in (-17, 17) for j in range(4)]
        elif i == 3: fill(box(x - 40, 158, x + 40, 226), (196, 186, 150), 1, 3); say(x, 164, "WASH HANDS", 11, (150, 44, 34), worn=False); say(x, 180, "BEFORE", 11, (44, 44, 48), worn=False); say(x, 196, "DENYING", 12, (44, 44, 48), worn=False); say(x, 211, "ANYTHING", 10, (44, 44, 48), worn=False)
        else:
            for k in (-22, 0, 22): s.mix((np.abs((X - x - k) + np.abs(Y - 214)) < 5) & (np.abs(Y - 214) < 15), (176, 138, 44), .8)
def lobby():
    m = s.wall(LIFT, W, "stone", np.zeros(W), (118, 108, 98)); s.hgt[m] *= .2; v = np.abs(s.noise(30) + s.noise(8) * .3); s.mix(m * (1 - s.step(v, .02, .1)), (74, 62, 56), .6); [s.mix(m & (np.abs(X - x) < 1.5), (54, 46, 42), .9) for x in range(LIFT, W, 70)]
    x0, x1, _ = DOORS; fill(box(x0 - 10, 126, x1 + 10, WALL), (112, 88, 44), 3); d = box(x0, 140, x1, WALL); fill(d, (96, 78, 58), 0, 2); s.mix(d & (X % 30 < 1.5), (52, 42, 34), .9); s.mix(d & (Y > 292), (54, 30, 30), .9); s.mix(d & (np.abs(Y - 236) < 3), (176, 150, 90), .9); s.own[d & (Y < 150)] = (200, 176, 120); s.mix(d & ((X < x0 + 8) | (X > x1 - 9)), (40, 34, 30), .7)
    fill(box(1858, 98, 1938, 122), (24, 22, 22), 1); say(1898, 98, "1  2  3   ", 17, (230, 120, 40), .32); say(1918, 98, "  -", 17, (255, 150, 50), 1.0)
    fill(box(1974, 226, 1990, 266), (132, 108, 56), 2); [glow(np.hypot(X - 1982, Y - 236 - 20 * k) < 4, c) for k, c in enumerate(((236, 190, 90), (70, 60, 44)))]
    q = box(2000, 112, 2072, 262); fill(box(1996, 108, 2076, 266), (112, 88, 44), 3); fill(q, (24, 24, 27), 1, 2)
    for k, (a, t) in enumerate((("1", "DOCK"), ("2", "THE LINE"), ("3", "LIES"), ("4", "LAWYERS"), ("5", "LAWYERS"), ("6", "OWNERS"))): y = 236 - 22 * k; say(2010, y, a, 12, (206, 198, 170), worn=False); say(2044, y, t, 11, (206, 198, 170) if k < 5 else (214, 170, 80), worn=False)
    s.mix(box(2004, 126, 2068, 139), (24, 24, 27), .35)
    for x in (1816, 2040): q = np.hypot((X - x) / 20, (Y - 356) / 13) < 1; fill(box(x - 15, 340, x + 15, 376), (96, 62, 42), 2); r = np.random.default_rng(x); [s.mix(np.abs((X - x) * math.cos(a) + (Y - 338) * math.sin(a)) + np.clip(np.hypot(X - x, Y - 338) - l, 0, 99) + 99 * ((X - x) * -math.sin(a) + (Y - 338) * math.cos(a) < 0) < 3, (70, 74, 40), .9) for a, l in zip(r.uniform(1.9, 4.4, 11), r.uniform(24, 52, 11))]     # Plants, past caring

def pulled():
    """One half of the lift's doors, the left one."""
    w, h = (DOORS[1] - DOORS[0]) // 2, WALL - DOORS[2]; y, x = np.mgrid[0:h, 0:w]; a = np.array((104, 92, 70)) * (.8 + .2 * np.sin(x * .09 + y * .02))[..., None] + s.fine[:h, :w, None] * 3; a[x % 20 < 1.5] *= .6; a[x > w - 3] = (26, 22, 20); a[y < 3] *= .5; return a
def slats(d):
    w = LONG // 3; y, x = np.mgrid[0:d, 0:w]; a = np.full((d, w, 3), (38.0, 39, 44)) + s.fine[:d, :w, None] * 2.5; k = (x + y // 2) % SLAT; a[k < 2] = (66, 69, 74); a[(k == 2) | (k == 3)] = (22, 22, 26); a[y < 3] *= .6; return a
def end():
    """What the belts come out of and go into."""
    w, h = 40, 66; y, x = np.mgrid[0:h, 0:w]; a = np.array((84, 88, 88)) + s.fine[:h, :w, None] * 4; a[(y < 3) | (x < 3)] *= 1.3; a[(y > h - 4) | (x > w - 4)] *= .5; q = (y > 12) & (y < 26) & (x > 5) & (x < w - 6); a[q] = np.where((((x + y) % 16) < 8)[..., None], (176, 138, 44), (28, 27, 28))[q]; a[np.hypot(x - 20, y - 44) < 9] = (40, 42, 46); a[np.hypot(x - 20, y - 44) < 4] = (120, 122, 120); return a
def bottle(i):
    a = np.zeros((26, 11, 4)); c = np.array(INK[i], float); a[6:, :, :3] = c * .7; a[6:, :3, :3] = c * .95 + 14; a[13:20, 1:10, :3] = (146, 142, 126); a[:6, 2:9, :3] = (140, 138, 128); a[6:, :, 3] = 255; a[:6, 2:9, 3] = 255; a[6, (0, 10), 3] = 0; return a
def stopped(o, i):
    """The machine when he is done with it: dark, and what was in it has run out through the glass."""
    x0 = at(i); a = o[TOP:WALL, x0:x0 + WIDE].copy(); h, w = a.shape[:2]; y, x = np.mgrid[0:h, 0:w]; r = np.random.default_rng(i + 40); a = a * .34 + np.array((7, 7, 9)); soot = np.clip(1.15 - np.hypot((x - 44) / 62, (y - 70) / 84) + s.mid[:h, :w] * .1, 0, .85)[..., None]; a *= 1 - soot * .75
    g = (x >= 12) & (x < 74) & (y >= 36) & (y < 134); t = np.arctan2(y - 92, x - 42); d = np.hypot(x - 42, (y - 92) * .8); edge = 21 + 8 * np.sin(t * 5 + i) + 5 * np.sin(t * 11 + 2 * i); a[g] = (7, 7, 9); p = g & (d > edge); a[p] = np.array((40, 50, 58)) + s.fine[:h, :w, None][p] * 4; a[g & (np.abs(d - edge) < 1.4)] = (126, 140, 148)
    c = np.array(INK[i], float); [a.__setitem__(slice(None), np.where(((np.abs(x - u) < k) & (y > 118) & (y < 118 + l))[..., None], c * .55, a)) for u, k, l in zip(r.uniform(16, 70, 7), r.uniform(1.5, 4, 7), r.uniform(16, 84, 7))]; a[np.hypot(x - 103, y - 124) < 5] = (214, 34, 24); return a

def layers():
    """{name: its picture, where its corner is}"""
    floors(); dock(); line(); between(); lobby(); s.mix((Y >= WALL) & (Y < WALL + 12), (18, 17, 19), .5); belts(); fill(box(LINE - 9, 0, LINE + 9, WALL + 8), (66, 66, 68), 3); fill(box(LIFT - 9, 0, LIFT + 9, WALL + 8), (66, 66, 68), 3)
    for x, on in ((120, 1), (300, .9), (470, .35), (700, .8), (930, .7), (1420, .75), (1640, .3)): tube(x, on=on)
    tube(1170, on=0); s.lamps += [(1898, 430, 150, .34, (1.25, 1.0, .68)), (1898, 210, 90, .26, (1.25, 1.0, .68)), (2036, 180, 60, .3, (1.25, 1.05, .75)), (1700, 480, 150, .3, (.95, 1.1, 1.0))]
    g = Y >= WALL; s.wet[g] = np.maximum(s.wet[g], .1); o = s.light(); n = 190; up = np.zeros_like(o); up[WALL:WALL + n] = o[WALL - n:WALL][::-1]; up = np.stack([s.blur(up[..., k], (7, 2.5)) for k in range(3)], -1); gloss = np.clip(s.wet * .75, 0, .7) * np.exp(-np.clip(Y - WALL, 0, None) / 150); o[g] = (o * (1 - gloss[..., None] * .2) + up * gloss[..., None])[g]
    out = {"all": (o, 0, 0), "slats": (slats(UPPER[2]), UPPER[0], UPPER[1]), "slats2": (slats(LOWER[2]), LOWER[0], LOWER[1]), "end": (end(), 0, 0), "door": (pulled(), DOORS[0], DOORS[2]), "door2": (pulled()[:, ::-1], 0, 0), **{f"stopped{i}": (stopped(o, i), at(i), TOP) for i in range(5)}, **{f"bottle{i}": (bottle(i), 0, 0) for i in range(5)}}
    return fitted(out)

def fitted(out):
    """All of them in the same few colours; the makers' own count for more, for there is little of them."""
    flat = {n: np.clip(np.nan_to_num(a), 0, 255).astype(np.uint8) for n, (a, *_) in out.items()}; one = np.concatenate([a[..., :3][a[..., 3] > 127] if a.shape[2] == 4 else a.reshape(-1, 3) for a in flat.values()]); few = [one[::3]]
    v = one.max(1).astype(int) - one.min(1); few += [np.repeat(one[v > 70], 3, 0), np.repeat(flat["all"][120:270, 1996:2076].reshape(-1, 3), 2, 0)] + [np.repeat(flat[f"bottle{i}"][..., :3].reshape(-1, 3), 30, 0) for i in range(5)]
    few = np.concatenate(few); few = few[:len(few) // 600 * 600]; pal = Image.fromarray(few.reshape(-1, 600, 3), "RGB").quantize(COLORS, method=2, kmeans=2, dither=0); done = {}
    for n, a in flat.items(): q = np.asarray(Image.fromarray(a[..., :3].copy(), "RGB").quantize(palette=pal, dither=0).convert("RGB")); done[n] = Image.fromarray(np.dstack([q, a[..., 3] if a.shape[2] == 4 else np.full(a.shape[:2], 255, np.uint8)]), "RGBA"), *out[n][1:]
    return done

def main():
    L = layers(); im = L["all"][0].copy(); put = lambda n, x, y: im.alpha_composite(L[n][0], (x, y))
    for n, (x, y, d) in (("slats", UPPER), ("slats2", LOWER)): [put(n, x + k * LONG // 3, y) for k in range(3)]; [put("end", x + k - 20, y) for k in (0, LONG)]
    [put(f"bottle{min(4, max(0, (x - FIRST + 40) // EACH))}", x, UPPER[1] + 6 + x * 7 % 13) for x in range(650, 1750, 37)]; put("stopped1", at(1), TOP); put("door", DOORS[0] - 24, DOORS[2]); im.convert("RGB").save(sys.argv[1] + "/works.png"); print(im.size)
if __name__ == "__main__": main()
