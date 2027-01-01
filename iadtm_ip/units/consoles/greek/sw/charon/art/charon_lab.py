#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The laboratory on wheels, the boss of the road: charon_lab.py <out.png> draws all of it on a sheet.

A lorry that has been everywhere: dirty panels with rivets, rust under every seam, and behind thick glass what the makers are working
on. All five have their mark on it, and it has their one address. It only ever drives along the street, so it is drawn from its two
sides, by hand and in the street's materials (charon_street.py), two dots to a unit. What moves has pictures of its own: the wheels,
what is in the tanks, the gun on its roof, the lamps.
"""
import math, os, sys
os.environ.setdefault("HI", "2")
import numpy as np
from PIL import Image
import charon_people as gp, charon_street as st

W, H, GROUND = 312, 176, 166                       # Of its picture, and where its wheels stand
TRAILER, CAB = (74, 304), (8, 70)                  # From x to x, when it drives to the left
ROOF, SIDE, SILL = 34, 78, 146                     # Lines: where the roof begins, where the side does, and where that ends
WHEELS = 40, 212, 250                              # Their middles
TANKS = (92, 132), (138, 178), (184, 224)          # From x to x
COLORS = 72                                        # Of all of it together
GUN = 150, 50                                      # Where the gun turns, on the roof
HATCH = 262, 296                                   # The door that the employees come out of
Y, X = np.mgrid[0:H, 0:W]
fine, soft, wide = (a[:H, :W] for a in (st.fine, st.noise(5), st.noise(17)))

def text(a, x, y, s, c, size=1, worn=0.0):
    """In the letters of the game, size dots each; worn: how much of it has come off."""
    r = np.random.default_rng(len(s) + x)
    for k in s:
        for j, row in enumerate(gp.FONT[k]) if k != " " else ():
            for i, v in enumerate(row):
                if v == "#":
                    q = (slice(y + j * size, y + j * size + size), slice(x + i * size, x + i * size + size)); m = r.random(a[q].shape[:2]) >= worn; a[q][m] = a[q][m] * .15 + np.array(c) * .85
        x += (len(gp.FONT[k][0]) if k != " " else 2) * size + size
    return x
def width(s, size=1): return sum((len(gp.FONT[k][0]) if k != " " else 2) * size + size for k in s) - size

def lab(right=False, hurt=0):
    """hurt: 0 whole, 1 shot at, 2 nearly done, 3 burnt out. To the right it is the same lorry from its other side."""
    a = np.zeros((H, W, 3)); on = np.zeros((H, W), bool); U = W - 1 - X if right else X; lit = 1.0 if not right else .93; r = np.random.default_rng(5)
    def box(x0, x1, y0, y1): return (U >= x0) & (U < x1) & (Y >= y0) & (Y < y1)
    def paint(m, c, grain=5.0, k=1.0): a[m] = ((np.array(c, float) + fine[..., None] * grain) * k)[m]; on[m] = True
    def shade(m, k): a[m] *= (k[..., None] if isinstance(k, np.ndarray) else k)[m] if isinstance(k, np.ndarray) else k
    def line(m, k): a[m] *= k
    # Under it: the frame, tanks and what hangs there
    paint(box(20, 300, SILL - 4, SILL + 8), (34, 34, 38), 3); paint(box(96, 190, SILL + 2, SILL + 13), (52, 50, 48)); line(box(96, 190, SILL + 2, SILL + 4), 1.5); line(box(96, 190, SILL + 10, SILL + 13), .55)
    for x in (118, 142, 166): line(box(x, x + 2, SILL + 2, SILL + 13), .5)
    # The trailer: its roof from above, its side
    x0, x1 = TRAILER; roof, side = box(x0, x1, ROOF, SIDE), box(x0, x1, SIDE, SILL)
    paint(roof, (118, 122, 116), 5); paint(side, (136, 138, 126), 4, lit); shade(side, 1.06 - .40 * (Y - SIDE) / (SILL - SIDE)); shade(roof, .84 + .2 * (Y - ROOF) / (SIDE - ROOF))
    line(box(x0, x1, SIDE - 2, SIDE), 1.32); line(box(x0, x1, SIDE, SIDE + 2), .62); line(box(x0, x1, ROOF, ROOF + 2), .6); line(box(x0, x0 + 2, ROOF, SILL), 1.18); line(box(x1 - 2, x1, ROOF, SILL), .6)
    for x in range(x0 + 23, x1 - 8, 23):                                                            # Panels, riveted
        line(box(x, x + 1, ROOF + 2, SILL), .66); line(box(x + 1, x + 2, ROOF + 2, SILL), 1.13)
        for y in range(ROOF + 5, SILL - 2, 6): line(box(x - 3, x - 2, y, y + 1), .55); line(box(x + 3, x + 4, y, y + 1), 1.3)
    band = box(x0, x1, SILL - 15, SILL - 2); paint(band, (128, 44, 32), 4, lit); line(box(x0, x1, SILL - 15, SILL - 14), 1.3); line(box(x0, x1, SILL - 2, SILL - 1), .5)
    # The tanks: thick frames, and a green dark behind the glass. What floats there is drawn by inside()
    for q0, q1 in TANKS:
        paint(box(q0 - 4, q1 + 4, SIDE + 6, SILL - 16), (84, 88, 88), 4); line(box(q0 - 4, q1 + 4, SIDE + 6, SIDE + 8), 1.5); line(box(q0 - 4, q1 + 4, SILL - 18, SILL - 16), .5)
        for x in (q0 - 3, q1 + 2):
            for y in range(SIDE + 9, SILL - 18, 7): line(box(x, x + 1, y, y + 1), 1.7); line(box(x, x + 1, y + 1, y + 2), .5)
        paint(box(q0, q1, SIDE + 9, SILL - 19), (18, 46, 30), 2)
    # The door at the back, hazard stripes round it
    d0, d1 = HATCH; m = box(d0 - 3, d1 + 3, SIDE + 7, SILL - 1); paint(m, (150, 118, 34), 4, lit); a[m & ((U + Y) // 5 % 2 == 0)] = (34, 32, 32); m = box(d0, d1, SIDE + 10, SILL - 1)
    if hurt < 2: paint(m, (92, 96, 94), 4, lit); line(box((d0 + d1) // 2, (d0 + d1) // 2 + 1, SIDE + 10, SILL - 1), .45); paint(box(d0 + 12, d0 + 15, SILL - 32, SILL - 24), (150, 146, 130)); paint(box(d0 + 3, d0 + 14, SIDE + 14, SIDE + 24), (30, 62, 40))
    else: paint(m, (14, 16, 18), 2); m = box(d0 + 3, d1 - 3, SIDE + 14, SILL - 1); a[m] += np.array((10, 44, 20)) * ((Y - SIDE) / (SILL - SIDE))[..., None][m]
    # On the roof: vats, pipes, a hatch, a fan; each throws a shadow
    def lump(x0, x1, y0, y1, h, c):
        line(box(x0 + 3, x1 + 5, y0 + 4, y1 + 4), .55); paint(box(x0, x1, y0 - h, y1 - h), c, 5); line(box(x0, x1, y0 - h, y0 - h + 1), 1.35); paint(box(x0, x1, y1 - h, y1), c, 4, .62); line(box(x1 - 2, x1, y0 - h, y1), .7)
    for x in (180, 200, 220): lump(x, x + 15, 48, 62, 7, (70, 80, 76)); paint(box(x + 3, x + 12, 44, 52), (48, 104, 50), 4); line(box(x + 3, x + 8, 44, 47), 1.5)
    lump(84, 112, 46, 64, 4, (88, 90, 88)); [line(box(86, 110, y, y + 1), .5) for y in range(45, 58, 3)]; lump(244, 266, 44, 64, 3, (58, 60, 64)); paint((U - 255) ** 2 + ((Y - 51) * 1.3) ** 2 < 64, (26, 26, 30), 2)
    for y, c in ((68, (112, 74, 44)), (72, (76, 84, 88))): paint(box(112, 296, y, y + 3), c, 4); line(box(112, 296, y, y + 1), 1.4); line(box(112, 296, y + 3, y + 5), .6)
    line((U - GUN[0] - 3) ** 2 + ((Y - GUN[1] - 3) * 1.5) ** 2 < 260, .6); paint((U - GUN[0]) ** 2 + ((Y - GUN[1]) * 1.5) ** 2 < 220, (62, 64, 66), 4); paint((U - GUN[0]) ** 2 + ((Y - GUN[1] + 2) * 1.5) ** 2 < 130, (88, 90, 90), 4)
    # The cab: an older lorry's, with a snow plough for whoever is in the way
    c0, c1 = CAB; paint(box(c0 + 8, c1, 70, 96), (112, 48, 36), 5); shade(box(c0 + 8, c1, 70, 96), .8 + .25 * (Y - 70) / 26); paint(box(c0 + 8, c1, 96, SILL + 2), (122, 50, 36), 4, lit); shade(box(c0 + 8, c1, 96, SILL + 2), 1.05 - .42 * (Y - 96) / 52)
    line(box(c0 + 8, c1, 94, 96), 1.35); line(box(c0 + 8, c1, 96, 97), .6); paint(box(c0 + 8, c0 + 16, 74, 120), (40, 52, 60), 3); line(box(c0 + 8, c0 + 10, 74, 120), 1.5)                                     # The windscreen, from the side
    paint(box(c0 + 22, c0 + 46, 101, 119), (26, 36, 42), 2); m = box(c0 + 22, c0 + 46, 101, 119); a[m & ((U + Y) % 23 < 5)] += (26, 32, 34); paint(box(c0 + 20, c0 + 48, 99, 101), (62, 34, 30)); paint(box(c0 + 20, c0 + 48, 119, 121), (170, 92, 70))
    line(box(c0 + 50, c0 + 51, 98, SILL), .5); line(box(c0 + 51, c0 + 52, 98, SILL), 1.2); paint(box(c0 + 42, c0 + 48, 125, 127), (150, 146, 136)); paint(box(c1 - 4, c1, 62, 128), (70, 72, 74), 4); line(box(c1 - 4, c1 - 3, 62, 128), 1.6); paint(box(c1 - 5, c1 + 1, 58, 63), (20, 20, 22))        # The exhaust
    paint(box(c0 + 2, c0 + 10, 122, SILL + 2), (74, 76, 78), 4); [line(box(c0 + 2, c0 + 10, y, y + 1), .5) for y in range(124, SILL, 4)]; paint(box(c0 + 4, c0 + 9, 126, 134), (206, 196, 150), 4)
    blade = (U >= c0 - 7 + np.abs(Y - 144) * .22) & (U < c0 + 2 + np.abs(Y - 144) * .22) & (Y >= 126) & (Y < GROUND - 1); paint(blade, (118, 104, 52), 5); a[blade & ((U + Y) // 6 % 2 == 0)] = (44, 40, 36); line(blade & (U < c0 - 5 + np.abs(Y - 144) * .22), 1.5)
    splash = blade & (soft + .5 * fine > .55); a[splash] = a[splash] * .25 + np.array((86, 18, 16)) * .75
    # Where the wheels go
    for x in WHEELS: paint((np.hypot(U - x, Y - 150) < 19) & (Y < SILL + 6), (18, 18, 20), 1)
    # What is written on it: the makers' five marks are all there, and the one address
    at = lambda x, w: W - x - w if right else x
    w = width("FREE SAMPLES", 2); signs = [(at(86, w), SILL - 13, "FREE SAMPLES", (232, 218, 186), 2)]; w = width("ONE OVERHEAD WAY"); signs.append((at(108, w), SILL + 5, "ONE OVERHEAD WAY", (188, 180, 160), 1))
    w = width("LAB", 2); text(a, at(24, w), 102 + 24, "LAB", (206, 190, 160), 1, .1)
    for k, maker in enumerate(("crate", "crate2", "fuel", "toxic", "rust")):
        name, ink, ink2, mark = gp.MAKERS[maker]; rows = mark.split(); x = at(232 + 15 * (k % 2), len(rows[0])); y = SIDE + 9 + 12 * (k // 2)
        for j, row in enumerate(rows):
            for i, v in enumerate(row):
                if v != "." and r.random() > .12 and y + j < H and 0 <= x + i < W: a[y + j, x + i] = np.array(gp.PROPS[ink if v == "#" else ink2][2]) * .72
    # Years of it: dirt from below, rust that runs from the seams, soot behind the exhaust
    body = on & (Y < SILL + 2) & ~np.any([box(q0, q1, SIDE + 9, SILL - 19) for q0, q1 in TANKS], 0)
    k = np.clip((Y - SILL + 34) / 42 + .22 * wide, 0, .74)[..., None] * (Y > SIDE)[..., None]; a[body] = (a * (1 - k) + np.array((46, 40, 34)) * k)[body]
    run = np.zeros(W)
    for x in r.integers(x0, x1, 46): run[x:x + r.integers(1, 4)] = r.uniform(.3, 1)
    for top, long in ((SIDE, 26), (SILL - 16, 14), (ROOF + 3, 18)): k = (run[U] * np.clip(1 - (Y - top) / (long * (.4 + run[U[:, :]])), 0, 1) * (Y >= top) * .62)[..., None]; a[body] = (a * (1 - k) + np.array((98, 50, 26)) * k)[body]; run = np.roll(run, 37)
    m = body & (soft * .7 + wide * .5 > 1.05); a[m] = a[m] * .45 + np.array((92, 52, 30)) * .55; k = np.clip(1 - np.hypot(U - 78, (Y - 62) * 1.2) / 46, 0, 1)[..., None] * .7; a[body] = (a * (1 - k) + np.array((20, 19, 20)) * k)[body]
    for x, y, t, c, n in signs: text(a, x, y, t, c, n, .05)
    # And what he has done to it
    if hurt:
        for _ in range((0, 26, 64, 84)[hurt]):
            x, y, s = r.integers(x0 - 50, x1 - 4), r.integers(ROOF + 4, SILL - 4), r.uniform(1.2, 2.6 + hurt); q = np.hypot(U - x, (Y - y) * 1.1); m = on & (q < s + 1.6) & body; a[m] = a[m] * .4 + np.array((150, 150, 142)) * .35; a[on & (q < s)] = (12, 11, 13)
        if hurt > 1:
            for x, y, s in ((118, 60, 15), (236, 92, 13), (52, 84, 12), (170, 80, 10)): q = np.hypot(U - x, Y - y) + 3.4 * soft; m = on & (q < s + 7); a[m] *= .42; m = on & (q < s); a[m] = (10, 9, 11); m = on & (q >= s) & (q < s + 1.6); a[m] = (122, 92, 66)
    if hurt == 3:
        g = a.mean(-1, keepdims=True); a = g * .34 + a * .10 + np.clip(wide, 0, 1)[..., None] * np.array((34, 16, 8)); hole = on & (Y < SIDE - 4) & (U > x0 + 20) & (wide + .4 * soft > .75); a[hole] = (9, 9, 11)
        for q0, q1 in TANKS: m = box(q0, q1, SIDE + 9, SILL - 19); a[m] = (10, 11, 12); m &= (soft + .6 * np.sin(U * .9) > .9) & (Y > SILL - 30); a[m] = (70, 84, 80)
        bust = on & (Y < ROOF + 16) & (soft + .05 * (ROOF + 8 - Y) > .7); on &= ~bust
    e = np.zeros_like(on)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): e |= np.roll(on, (dy, dx), (0, 1))
    a[e & ~on] = (10, 9, 12); on |= e; return Image.fromarray(np.dstack([a.clip(0, 255), on * 255]).astype(np.uint8), "RGBA")

def inside(n, k, mad=False):
    """What floats in tank n, in the k-th of eight pictures: somebody, hung upside down, with too many arms, or only a suit."""
    w, h = TANKS[n][1] - TANKS[n][0], SILL - 19 - SIDE - 9; y, x = np.mgrid[0:h, 0:w].astype(float); t = 2 * math.pi * k / 8; a = np.zeros((h, w, 3)); u = np.abs(x - w / 2) / (w / 2)
    a[:] = np.array((26, 84, 44)) * (1.25 - .7 * u[..., None] ** 2) * (1.12 - .4 * (y / h)[..., None]); a += (np.sin(x * .5 + 2 * np.sin(y * .22 + t)) > .93)[..., None] * np.array((10, 26, 12))
    bob = 1.6 * math.sin(t + n * 2); cx = w / 2 + 1.2 * math.cos(t + n); dark = np.array((10, 26, 16)); skin = np.array((52, 104, 56))
    def limb(x0, y0, x1, y1, r, c=dark):
        d = np.array((x1 - x0, y1 - y0)); q = np.clip(((x - x0) * d[0] + (y - y0) * d[1]) / (d @ d + 1e-6), 0, 1); z = np.hypot(x - x0 - q * d[0], y - y0 - q * d[1]); a[z < r] = c; a[(z < r - .9) & (x - x0 - q * d[0] < -.2 * r)] = c * 1.5 + 6
    wave = lambda f: 2.2 * math.sin(t + f)
    if n == 0:                                                                                    # Somebody, asleep
        y0 = 9 + bob; limb(cx, y0 + 8, cx + wave(1) * .4, y0 + 19, 4.4, skin); limb(cx - 3, y0 + 8, cx - 9 + wave(0), y0 + 16, 1.6, skin); limb(cx + 3, y0 + 8, cx + 9 + wave(2), y0 + 13, 1.6, skin); limb(cx - 2, y0 + 19, cx - 4 + wave(3), h - 1, 1.9, skin); limb(cx + 2, y0 + 19, cx + 4 + wave(4), h - 1, 1.9, skin); limb(cx, y0, cx, y0 + 1, 4.2, skin); a[(np.hypot(x - cx + 1.6, y - y0) < 1) | (np.hypot(x - cx - 1.6, y - y0) < 1)] = (8, 16, 10)
    elif n == 1:                                                                                  # Not from here: a long head, no mouth, eyes that are open
        y0 = 11 + bob; limb(cx, y0 + 10, cx, y0 + 20, 2.6, skin * .9); [limb(cx, y0 + 11, cx + s * (10 + q) + wave(q), y0 + 14 + 4 * q, 1.1, skin * .9) for s in (-1, 1) for q in range(3)]; limb(cx, y0 - 3, cx, y0 + 3, 6.2, skin); q = (np.hypot((x - cx + 2.8) * 1.0, (y - y0 - 1.5) * .7) < 1.7) | (np.hypot((x - cx - 2.8) * 1.0, (y - y0 - 1.5) * .7) < 1.7); a[q] = (196, 255, 120) if mad or k in (3, 4) else (6, 10, 8)
    else:                                                                                         # A suit and a tie; whoever was in it has dissolved
        y0 = 8 + bob; limb(cx, y0 + 2, cx, y0 + 15, 5.4, np.array((22, 30, 40))); limb(cx - 5, y0 + 2, cx - 11 + wave(1), y0 + 14, 2, np.array((22, 30, 40))); limb(cx + 5, y0 + 2, cx + 11 + wave(2), y0 + 9, 2, np.array((22, 30, 40))); limb(cx - 2, y0 + 16, cx - 3 + wave(3), h - 1, 2.1, np.array((22, 30, 40))); limb(cx + 2, y0 + 16, cx + 3 + wave(4), h - 1, 2.1, np.array((22, 30, 40))); limb(cx, y0, cx + wave(0) * .5, y0 + 10, 1, np.array((120, 34, 30)))
    for i in range(7): q = np.hypot(x - (5 + i * 29 % (w - 9)) - math.sin(t + i), y - (h - (k * h / 8 * (1 + i % 2) + i * 13) % h)); a[q < 1.5 - i % 2 * .5] = (150, 220, 140)
    a[(x - y * .5 > 4) & (x - y * .5 < 7)] += (20, 34, 26); a[(x - y * .5 > 9) & (x - y * .5 < 10)] += (16, 28, 20); a[:2] *= .5; a[:, :2] *= .6; a[:, -2:] *= .5
    return Image.fromarray(np.dstack([a.clip(0, 255), np.full((h, w), 255)]).astype(np.uint8), "RGBA")

def wheel(k):
    """In the k-th of four positions."""
    n = 35; y, x = np.mgrid[0:n, 0:n] - 17.0; d = np.hypot(x, y); q = np.arctan2(y, x) + k * math.pi / 2 / 4 * .8; a = np.zeros((n, n, 3)); a[:] = np.array((30, 29, 31)) + fine[:n, :n, None] * 4; a[(d > 13.6) & (np.sin(q * 22) > .2)] = (16, 15, 17); a[d < 9.5] = np.array((86, 76, 66)) * .8 + fine[:n, :n, None][d < 9.5] * 5; a[(d < 9.5) & (d > 8.3)] = (126, 112, 96); a[(d < 7.6) & (d > 3.6) & (np.sin(q * 5) > .15)] = (24, 22, 24); a[d < 2.6] = (128, 120, 106); a *= (1.1 - .018 * (y + x * .5))[..., None]
    a[(y > 9) & (d > 10)] = a[(y > 9) & (d > 10)] * .7 + np.array((14, 12, 10)); return Image.fromarray(np.dstack([a.clip(0, 255), (d < 17) * 255]).astype(np.uint8), "RGBA")

def gun(k, n=16):
    """A battery of syringes on a mount, seen from above, in the k-th of n directions: 0 is right, and on clockwise."""
    s = 56; im = np.zeros((s, s, 4)); y, x = np.mgrid[0:s, 0:s] - s / 2 + .5; t = 2 * math.pi * k / n; c, q = math.cos(t), math.sin(t); v = y / gp.SI; f, g = x * c + v * q, -x * q + v * c; up = 0
    def part(m, col): im[m, :3] = np.array(col) + fine[:s, :s, None][m] * 4; im[m, 3] = 255
    part(np.hypot(x, v) < 10, (60, 62, 66)); part((f > -12) & (f < 9) & (np.abs(g) < 9), (84, 88, 88)); part((f > -12) & (f < 9) & (np.abs(np.abs(g) - 8.2) < 1), (46, 48, 52))
    for j in (-6, -2, 2, 6): part((f > 2) & (f < 17) & (np.abs(g - j) < 1.5), (118, 150, 128)); part((f > 8) & (f < 15) & (np.abs(g - j) < .9), (96, 196, 84)); part((f >= 17) & (f < 24) & (np.abs(g - j) < .7), (176, 180, 176))
    part((f > -16) & (f < -11) & (np.abs(g) < 6), (120, 46, 36)); part(np.hypot(f + 4, g) < 4, (40, 42, 46)); part(np.hypot(f + 4, g) < 2.2, (188, 60, 40)); on = im[..., 3] > 0
    im[on & (y - .6 * x > 9), :3] *= .72; e = np.zeros_like(on)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)): e |= np.roll(on, (dy, dx), (0, 1))
    im[e & ~on] = (10, 9, 12, 255); return Image.fromarray(im.clip(0, 255).astype(np.uint8), "RGBA")

def whole(right=False, hurt=0, k=0, aim=None):
    """All of it together, as the game puts it together."""
    im = lab(right, hurt); at = lambda x, w: W - x - w if right else x
    if hurt < 3:
        for n, (q0, q1) in enumerate(TANKS): im.alpha_composite(inside(n, k % 8, hurt > 1), (at(q0, q1 - q0), SIDE + 9))
    for x in WHEELS: w = wheel(k % 4); w = Image.fromarray((np.asarray(w) * np.array((.4, .38, .4, 1))).astype(np.uint8), "RGBA") if hurt == 3 else w; im.alpha_composite(w, (at(x - 17, 35), GROUND - 35))
    if hurt < 3: im.alpha_composite(gun(aim if aim is not None else 0 if right else 8), (at(GUN[0] - 28, 56), GUN[1] - 32))
    return im

def parts():
    """For the game: {name: [(picture, where in it the middle of the lorry on the ground is)]}, all in the same few colours."""
    mid = W // 2; dead = Image.fromarray((np.asarray(wheel(0)) * np.array((.4, .38, .4, 1))).astype(np.uint8), "RGBA")
    out = {"lab": [(lab(False, h), mid, GROUND) for h in range(4)], "tank": [(inside(n, k, m), mid - TANKS[n][0], GROUND - SIDE - 9) for n, m in ((0, 0), (1, 0), (2, 0), (1, 1)) for k in range(8)],
           "wheel": [(w, 17, 35) for w in (*map(wheel, range(4)), dead)], "labgun": [(gun(k), mid - GUN[0] + 28, GROUND - GUN[1] + 32) for k in range(16)]}
    flat = [np.asarray(p) for v in out.values() for p, _, _ in v]; dots = np.concatenate([a[a[..., 3] > 127][:, :3] for a in flat]); dots = dots[:len(dots) // 400 * 400]; pal = Image.fromarray(dots.reshape(-1, 400, 3), "RGB").quantize(COLORS, dither=0)
    few = lambda p: Image.merge("RGBA", (*p.convert("RGB").quantize(palette=pal, dither=0).convert("RGB").split(), p.getchannel("A"))); return {k: [(few(p), x, y) for p, x, y in v] for k, v in out.items()}

def main():
    o = Image.new("RGBA", (2 * W, 4 * H), (58, 56, 54, 255))
    for i in range(4): o.alpha_composite(whole(False, i, i, 8 + i), (0, i * H)); o.alpha_composite(whole(True, i, i + 4, 16 - 2 * i & 15), (W, i * H))
    o.save(sys.argv[1])
if __name__ == "__main__": main()
