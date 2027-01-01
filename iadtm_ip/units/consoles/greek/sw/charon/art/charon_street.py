#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What the street of level 2 is made of: asphalt, paving, brick, plaster, windows, shutters, rubble, and the light on them.

Each dot of the sheet has a colour, a height and a wetness; the light comes last: a cold sky, the lamps and windows, and the
fires. charon_road.py lays the street out with these."""
import math
import numpy as np
from PIL import Image, ImageDraw

def blur(a, s):
    """A soft average, round the edges and in again."""
    sy, sx = s if isinstance(s, tuple) else (s, s); fy, fx = np.fft.fftfreq(a.shape[0])[:, None], np.fft.rfftfreq(a.shape[1])[None]
    return np.fft.irfft2(np.fft.rfft2(a) * np.exp(-2 * math.pi ** 2 * ((fy * sy) ** 2 + (fx * sx) ** 2)), a.shape)
W, H = 2080, 700; WALL, KERB, NEAR = 332, 386, 644                # Where the fronts end, and the road begins and ends
rng = np.random.default_rng(5); Y, X = np.mgrid[0:H, 0:W].astype(float)
col = np.zeros((H, W, 3)); hgt = np.zeros((H, W)); wet = np.zeros((H, W)); own = np.zeros((H, W, 3)); fires = []

def noise(s, sy=None):
    n = blur(rng.normal(size=(H, W)), (sy or s, s)); return n / n.std()
def fbm(*s): return sum(noise(k) * w for k, w in s) / math.sqrt(sum(w * w for _, w in s))
def cells(n, warp, box):
    """Distance to the nearest edge between n cells, and which cell: cracks, slabs, chunks."""
    y0, y1 = box; g = math.sqrt((y1 - y0) * W / n); u, v = (Y - y0 + noise(9) * warp + noise(2) * warp * .3) / g + 4, (X + noise(9) * warp + noise(2) * warp * .3) / g + 4
    j = rng.random((int(H * 2 / g) + 12, int(W / g) + 12, 2)); iy, ix = np.floor(u).astype(int), np.floor(v).astype(int); a, b, who = np.full((H, W), 9.0), np.full((H, W), 9.0), np.zeros((H, W), int)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            y, x = np.clip(iy + dy, 0, j.shape[0] - 1), np.clip(ix + dx, 0, j.shape[1] - 1); d = np.hypot(iy + dy + j[y, x, 0] - u, ix + dx + j[y, x, 1] - v); near = d < a; b = np.where(near, a, np.minimum(b, d)); who = np.where(near, y * j.shape[1] + x, who); a = np.where(near, d, a)
    return (b - a) * g, who
def mix(m, c, a=1.0): m = np.clip(m * a, 0, 1)[..., None]; col[:] = col * (1 - m) + np.asarray(c, float) * m
def step(x, a, b): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def spots(*at): return np.clip(sum(k * np.exp(-((X - x) / w) ** 2) for x, w, k in at), 0, 1)
RUIN = .1 + .9 * spots((1650, 200, 1), (900, 90, .5), (610, 90, .4))                # How far it has gone here: 0 is an ordinary street
lamps = []
grain = rng.normal(size=(H, W)); fine = noise(.7); mid = noise(3); big = fbm((60, 1), (22, .8), (9, .4))

def road():
    m = (Y >= KERB) & (Y < NEAR); stones = blur(rng.random((H, W)), .55); stones = (stones - stones.mean()) / stones.std()
    c = np.array((52, 51, 54)) + (stones * 6 + big * 5 + fine * 2)[..., None] * (1, .98, .95); c[stones > 1.9] += (26, 24, 20)
    col[m] = c[m]; hgt[m] = (stones * .35 + big * .5)[m]
    lane = np.exp(-((Y - 458) / 26) ** 2) + np.exp(-((Y - 572) / 26) ** 2); mix(m * lane, (38, 37, 40), .45)                   # Worn by wheels
    for x0, x1, y0, y1 in ((90, 330, 430, 500), (1230, 1400, 540, 620), (1760, 1960, 420, 486)):                                # Patches, with tar round them
        e = np.minimum(np.minimum(X - x0, x1 - X), np.minimum(Y - y0, y1 - Y)) + mid * 1.4; p = m & (e > 0); mix(p * 1.0, (39, 39, 44), .75); hgt[p] += .9; mix(m & (np.abs(e) < 2.2), (20, 20, 24), .9)
    e, i = cells(190, 7, (KERB - 20, NEAR + 20)); some = step(noise(48) - .55, .0, .9); w = 1.1 + some * 1.3; k = m * (1 - step(e, w * .5, w * 1.7)) * some * step(RUIN, .1, .6); mix(k, (15, 14, 17), .95); hgt[:] -= k * 3.4   # Cracks where the road is tired
    e, _ = cells(1500, 3, (KERB - 20, NEAR + 20)); bad = step(noise(30), 1.5, 2.2); k = m * (1 - step(e, .5, 1.7)) * bad * RUIN; mix(k, (17, 16, 19), .9); hgt[:] -= k * 2.4
    for x, y, r in ((1480, 590, 30), (760, 470, 20)):                                                         # Holes down to the gravel
        d = np.hypot(X - x, (Y - y) * 1.6) + mid * 3 + noise(7) * 4; p = m * (1 - step(d, r - 4, r + 1)); mix(p, (62, 54, 46), .8); mix(p * (stones > .5), (88, 80, 70), .8); hgt[:] -= p * 5 - p * stones * 1.1
        q = m * (1 - step(d, r * .45, r * .62)); wet[:] = np.maximum(wet, q); mix(q, (20, 22, 28), .85)
    line = m & (np.abs(Y - 515) < 3.2) & (X % 150 < 92); mix(line * (step(fine + mid * .6 + big * .5, -.9, .5)), (150, 122, 60), .62)
    for y in (KERB + 14, NEAR - 14): mix((np.abs(Y - y) < 1.8) * step(fine + mid + big * .4, -.4, .8), (140, 138, 132), .5)
    p = m * step(big + noise(14) * .4, 1.05, 1.35); wet[:] = np.maximum(wet, p); mix(p, (24, 26, 33), .7); hgt[:] = hgt * (1 - wet * .92)   # Puddles lie flat
    mix(m * step(noise(8) + noise(26), 2.2, 3.2), (16, 14, 16), .7)                                                          # Oil
    for x, w0 in ((410, 9), (438, 9)): t = np.abs(X - x - 120 * np.sin((Y - KERB) / 190)) < w0 * .5; mix(m * t * step(mid + fine, -1, .8), (22, 21, 24), .6)

def paving(y0, y1):
    m = (Y >= y0) & (Y < y1); s = 44; row = ((Y - y0) // 27).astype(int); xs = X + row * 19; k = (xs // s).astype(int) + row * 97; tone = rng.normal(size=9000)[k % 9000]; tilt = rng.normal(size=9000)[(k * 7) % 9000]
    c = np.array((94, 91, 88)) + (tone * 7 + big * 6 + fine * 5 + mid * 3)[..., None]; col[m] = c[m]; hgt[m] = (fine * .5 + tilt * .05 * (xs % s) + tone * .8)[m]
    e = np.minimum(np.minimum(xs % s, s - xs % s), np.minimum((Y - y0) % 27, 27 - (Y - y0) % 27)) + fine * .4; j = m * (1 - step(e, .4, 1.9)); mix(j, (30, 28, 28), .9); hgt[:] -= j * 2.6; mix(m * (e < 4) * step(noise(6), .8, 1.6), (52, 60, 36), .7)                # Moss
    d, _ = cells(260, 4, (y0 - 20, y1 + 20)); b = step(noise(26), .9, 1.6); q = m * (1 - step(d, .5, 1.9)) * b * RUIN; mix(q, (24, 22, 23), .95); hgt[:] -= q * 3; mix(m * step(noise(16), 1, 2.2), (48, 44, 43), .7)
def kerb(y, up):
    m = (Y >= y) & (Y < y + 9); j = X % 58; c = np.array((116, 112, 106)) * (1.0 if up else .8) + (fine * 7 + mid * 4)[..., None]; f = Y - y; col[m] = c[m]; hgt[m] = fine[m] * .4; mix(m & (f > 4), (48, 46, 47), .75); mix(m & (j < 1.6), (24, 22, 23), .9); mix(m * step(mid + noise(9), 1.6, 2.4), (44, 41, 40), .8)
    g = (Y >= y + 9) & (Y < y + 24); mix(g * (1 - (Y - y - 9) / 15), (18, 17, 20), .75)

def sky(x0, x1):
    m = (X >= x0) & (X < x1) & (Y < WALL); t = Y / WALL; s = fbm((40, 1), (15, .6), (5, .25)); own[m] = (np.stack([22 + 62 * t ** 1.8, 24 + 30 * t ** 2, 40 + 14 * t], -1) + (s * 9)[..., None] * (1, .55, .45))[m]; col[m] = 0; hgt[m] = 0; x = x0
    for far, tint in ((0, (34, 22, 26)), (1, (20, 15, 19))):                                                                  # The city behind, broken off
        x = x0
        while x < x1:
            w, h = int(rng.uniform(20, 52)), rng.uniform(50, 130) * (1 - .3 * far); top = WALL - h + np.cumsum(rng.normal(0, 1.6, W)); q = m & (X >= x) & (X < x + w) & (Y > top[None, :] + (rng.random(W)[None] > .8) * 5); own[q] = tint; own[q & (X % 7 < 3) & (Y % 9 < 4) & (rng.random((H // 9 + 1, W // 7 + 1))[(Y // 9).astype(int), (X // 7).astype(int)] > .72)] = ((196, 158, 92) if rng.random() < .85 else (190, 84, 30)); x += w + int(rng.uniform(-4, 8))

def wall(x0, x1, kind, top, tint):
    m = (X >= x0) & (X < x1) & (Y >= top[None, :]) & (Y < WALL); own[m] = 0
    if kind == "brick":
        r = (Y // 5).astype(int); xs = X + (r % 2) * 6; k = r * 311 + (xs // 12).astype(int); t = rng.normal(size=9973)[k % 9973]; j = np.minimum(xs % 12, Y % 5) < 1; c = np.array(tint) + (t * 9 + big * 6 + fine * 3)[..., None] * (1, .75, .7); c[j] = np.array((70, 64, 60)) + (fine[j] * 5)[:, None]; col[m] = c[m]; hgt[m] = np.where(j, -1.3, .35 * t + fine * .3)[m]
        p = m * step(noise(20) + noise(5) * .35 + RUIN * 1.2, 1.9, 2.05); mix(p, np.array((112, 105, 94))[None, None] + (fine * 5 + mid * 5)[..., None], .85); hgt[:] += p * 1.8 - p * j * hgt          # What is left of the plaster
    else:
        c = np.array(tint) + (big * 6 + mid * 3 + fine * 4)[..., None]; col[m] = c[m]; hgt[m] = (fine * .35 + mid * .3)[m]; j = (np.abs((Y - WALL + 188) % 62) < 1.2) | (np.abs((X - x0) % 118) < 1.2); mix(m & j, (34, 33, 34), .8); hgt[m & j] -= 2
        d, _ = cells(120, 6, (0, WALL)); q = m * (1 - step(d, .4, 1.6)) * step(noise(30), .2, 1); mix(q, (28, 26, 27), .9); hgt[:] -= q * 2; p = m * step(noise(9) + RUIN, 2.3, 2.5); mix(p, (70, 60, 52), .8); hgt[:] -= p * 2.2; mix(p * (np.abs(Y % 9 - 4) < 1), (92, 50, 28), .8)     # Spalled to the steel
    drip = blur(rng.normal(size=(H, W)), (34, 1.3)); drip /= drip.std(); mix(m * step(drip, .8, 2.4) * (.35 + .65 * RUIN), (30, 27, 27), .45); mix(m * step(Y, WALL - 46, WALL), (34, 30, 29), .65); return m
def window(m, x, y, w, h, how):
    r = lambda a, b, c, d: (X >= a) & (X < c) & (Y >= b) & (Y < d) & m
    q = r(x - 3, y - 5, x + w + 3, y); mix(q, (98, 92, 86), .8); hgt[q] = 1.5; q = r(x - 4, y + h, x + w + 4, y + h + 4); mix(q, (108, 102, 95), .85); hgt[q] = 2; mix(r(x - 3, y + h + 4, x + w + 3, y + h + 8), (20, 18, 19), .7)
    q = r(x, y, x + w, y + h); col[q] = (9, 9, 12); hgt[q] = 0; mix(r(x, y, x + 3, y + h), (44, 40, 38), .9); mix(r(x, y, x + w, y + 3), (5, 5, 7), 1)
    if how == "lit":
        warm = np.array(((236, 184, 104), (222, 196, 140), (240, 170, 84))[int(rng.integers(3))]) * rng.uniform(.62, .95); f = .72 + .28 * (1 - (Y - y) / h); own[q] = (f[..., None] * warm)[q]; cur = q & (np.abs(X - x - w / 2) > w * rng.uniform(.26, .42)); own[cur] *= (.66 + .12 * np.sin(X * 1.3))[cur][:, None]; lamps.append((x + w / 2, y + h * .6, 46, .30, (1.3, 1.0, .58)))
        if rng.random() < .4: px = x + w * rng.uniform(.35, .65); own[q & (np.hypot(X - px, Y - y - h * .5) < 4.5) | q & (np.abs(X - px) < 8 - np.clip(y + h * .72 - Y, 0, 4)) & (Y > y + h * .62)] = (38, 28, 24)
        bar = q & ((np.abs(X - x - w / 2) < 1.2) | (np.abs(Y - y - h * .45) < 1.2)); own[bar] = (40, 32, 28)
    elif how == "dark": mix(q, (24, 31, 42), .95); mix(q & (np.abs((X - x) + (Y - y) * .7 - w * .7) < 4), (66, 78, 92), .5); mix(q & ((np.abs(X - x - w / 2) < 1.2) | (np.abs(Y - y - h * .45) < 1.2)), (52, 48, 46), .9)
    elif how == "boards":
        for b in range(4):
            c = y + 3 + b * h / 4; s = rng.uniform(-.13, .13); e = np.abs(Y - c - s * (X - x) - 3) ; p = r(x - 3, y, x + w + 3, y + h) & (e < h / 9); g = noise(12, .8); mix(p, np.array((84, 68, 50))[None, None] + (g * 8 + rng.normal() * 7)[..., None], 1); hgt[p] = 2 + g[p] * .4
    elif how == "glass":
        a = rng.uniform(0, 6.3, 5); cx, cy = x + w * rng.uniform(.3, .7), y + h * rng.uniform(.3, .6); t = np.arctan2(Y - cy, X - cx); d = np.hypot(X - cx, Y - cy); p = q & (d > 8 + 5 * np.sin(t * 5 + a[0]) + 4 * np.sin(t * 9 + a[1])); mix(p, (38, 46, 56), .85); mix(p & (np.abs((X - x) + (Y - y) * .7 - w * .8) < 3), (84, 96, 106), .5)
    elif how == "fire":
        n = noise(3.5) * 2.2; f = np.clip((Y - y) / h + n * .1 - .18, 0, 1); own[q] += (f[..., None] * (250, 118, 34) + (f[..., None] ** 3) * (0, 90, 60))[q]; fires.append((x + w / 2, y + h * .7, 95, 1.0))
    if how in ("fire", "burnt", "boards"): mix(r(x + w / 2 - 1, y, x + w / 2 + 1, y + h) & (how != "boards"), (30, 27, 26), 1)
    if how in ("fire", "burnt"): d = np.abs(X - x - w / 2) / (w * .62 + (y - Y) * .16) + mid * .1; mix(m * (Y < y) * (1 - step(d, .45, 1.1)) * (1 - step(y - Y, 20, 78)), (13, 12, 13), .78); mix(m * (Y >= y - 6) * (Y < y + h) * (np.abs(X - x - w / 2) > w / 2) * (1 - step(d, .8, 1.5)), (18, 16, 17), .7)

def shop(m, x0, x1, y, rgb):
    """Open for business: a large pane, shelves, and light on the pavement."""
    q = m & (X >= x0) & (X < x1) & (Y >= y) & (Y < WALL - 12); f = .62 + .3 * np.exp(-((Y - y - 6) / 26) ** 2); own[q] = (f[..., None] * np.array(rgb))[q]; col[q] = 0; hgt[q] = 0
    for sy in range(int(y) + 20, WALL - 14, 17):
        own[q & (np.abs(Y - sy) < 1.3)] = (58, 50, 46); x = x0 + 5
        while x < x1 - 6: w, h = rng.uniform(4, 9), rng.uniform(5, 12); c = np.array(((176, 60, 46), (196, 186, 160), (52, 128, 122), (186, 150, 62), (88, 92, 110))[int(rng.integers(5))]) * .75; own[q & (X >= x) & (X < x + w) & (Y >= sy - h) & (Y < sy - 1)] = c; x += w + rng.uniform(1, 5)
    f = m & (X >= x0 - 4) & (X < x1 + 4) & (Y >= y - 4) & (Y < WALL) & ~q; mix(f, (58, 54, 54), 1); own[f] = 0; hgt[f] = 1.5; own[q & (np.abs(X - (x0 + x1) / 2) < 1.5)] = (44, 40, 40); own[q & (np.abs((X - x0) + (Y - y) * .8 - (x1 - x0) * .55) < 7)] += 26; k = np.array(rgb) / 190
    for x in np.arange(x0 + 20, x1, 44): lamps.append((x, WALL + 8, 74, .42, tuple(k)))
def neon(x, y, text, size, c):
    from PIL import ImageFont
    im = Image.new("L", (W, H)); f = ImageFont.truetype("DejaVuSans-Bold.ttf", size); g = ImageDraw.Draw(im); w = g.textlength(text, f); q = (X >= x - w / 2 - 12) & (X < x + w / 2 + 12) & (Y >= y - 5) & (Y < y + size + 7); col[q] = (30, 29, 33); own[q] = 0; hgt[q] = 2; g.text((x - w / 2, y), text, 255, f); a = np.asarray(im) / 255.0; own[:] = own + (a[..., None] + blur(a, 4)[..., None] * .7) * np.array(c); lamps.append((x, y + 10, 80, .45, tuple(np.array(c) / 170)))
def lamp(x, on=True):
    """A street lamp at the kerb; its cone falls on pavement and road."""
    y = KERB - 4; p = (np.abs(X - x) < 2) & (Y > 92) & (Y < y) | (np.abs(X - x) < 4) & (Y > y - 14) & (Y < y) | (np.abs(Y - 92) < 1.8) & (X >= x - 1) & (X < x + 26); col[p] = (62, 64, 68); own[p] = 0; hgt[p] = 0; h = (np.abs(Y - 95) < 3) & (np.abs(X - x - 28) < 9); col[h] = (70, 72, 76); own[h] = 0
    if on: b = (np.abs(Y - 99) < 2) & (np.abs(X - x - 28) < 8); own[b] = (255, 226, 160); own[:] = own + (np.exp(-np.hypot(X - x - 28, Y - 100) / 13) * .5)[..., None] * (190, 150, 86); lamps.append((x + 28, KERB + 40, 135, .85, (1.25, 1.0, .62)))
def shutter(m, x0, x1, y, bent=True):
    q = m & (X >= x0) & (X < x1) & (Y >= y); d = np.exp(-(((X - (x0 * .6 + x1 * .4)) / 24) ** 2 + ((Y - y - 34) / 20) ** 2)) * bent; r = (Y + d * 6) % 6; c = np.array((82, 84, 86)) + (fine * 4 + big * 5)[..., None]; col[q] = c[q]; hgt[q] = (np.sin(r / 6 * 2 * math.pi) * 1.5 - d * 9)[q]; mix(q * step(noise(5) + noise(16), 1.0, 2.2), (96, 52, 28), .85); mix(q & (r < 1), (30, 30, 33), .7); mix(q * step(Y, WALL - 22, WALL), (36, 31, 29), .7)
    f = m & (((np.abs(X - x0) < 3) | (np.abs(X - x1) < 3)) & (Y >= y - 2) | (np.abs(Y - y + 3) < 4) & (X >= x0) & (X < x1)); mix(f, (56, 52, 50), .95); hgt[f] = 2.4
def doorway(m, x, y, w): q = m & (np.abs(X - x) < w / 2) & (Y >= y); col[q] = (8, 8, 11); hgt[q] = 0; e = m & (np.abs(np.abs(X - x) - w / 2 - 2) < 2.5) & (Y >= y - 4); mix(e, (76, 70, 65), 1); hgt[e] = 2; mix(q & (X < x - w / 2 + 4), (38, 34, 32), .9)
def letters(m, x, y, text, size, c):
    """Painted a long time ago."""
    import charon_people as gp
    im = Image.new("L", (W, H)); g = ImageDraw.Draw(im); f = __import__("PIL.ImageFont", fromlist=["x"]).truetype("DejaVuSans-Bold.ttf", size); g.text((x, y), text, 255, f); q = np.asarray(im) / 255.0; mix(m * q * step(fine * .5 + mid * .6 + noise(7) * .8, -1.1, .7), c, .8)
def rubble(x, y, w, h, n, brick):
    """Chunks, the far ones first."""
    for _, px, py, s in sorted((y + (v := abs(rng.normal()) * h * .5), x + rng.normal() * w * .42, v, rng.uniform(2, 9) ** 1.0) for _ in range(n)):
        cy = y + py - max(0, 1 - abs(px - x) / w * 1.6) * h * .7 + 0; a = np.sort(rng.uniform(0, 6.28, 7)); rr = s * rng.uniform(.7, 1.15, 7); y0, y1, x0, x1 = (int(v) for v in (max(0, cy - 12), min(H, cy + 13), max(0, px - 12), min(W, px + 13)))
        if x0 >= x1 or y0 >= y1: continue
        yy, xx = np.mgrid[y0:y1, x0:x1]; t = np.arctan2((yy - cy) * 1.35, xx - px) % 6.28; d = np.hypot(xx - px, (yy - cy) * 1.35); r = np.interp(t, np.r_[a[-1] - 6.28, a, a[0] + 6.28], np.r_[rr[-1], rr, rr[0]])
        sh = np.hypot(xx - px - 2, (yy - cy - 2) * 1.35) < r; col[y0:y1, x0:x1][sh] *= .5; own[y0:y1, x0:x1][sh] *= .5; q = d < r; b = np.array((104, 60, 46) if rng.random() < brick else (104, 99, 93)) * rng.uniform(.6, 1.1); up = (yy - cy) < -r * .15 + (xx - px) * rng.uniform(-.5, .5)
        col[y0:y1, x0:x1][q] = (b * np.where(up, 1.18, .62)[..., None] + fine[y0:y1, x0:x1, None] * 6)[q]; own[y0:y1, x0:x1][q] = 0; hgt[y0:y1, x0:x1][q] = 1.2; wet[y0:y1, x0:x1][q] = 0

def light():
    g = blur(hgt, .5); gy, gx = np.gradient(g); n = np.stack([-gx, -gy, np.full_like(gx, 1.25)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
    sun = np.clip(n @ np.array((-.45, -.55, .70)), 0, 1); out = col * (.32 + .76 * sun[..., None]) * (.78, .87, 1.04)
    for x, y, r, s, c in [(*f, (1.75, .86, .36)) for f in fires] + lamps:
        dx, dy = x - X, (y - Y) * 1.25; d2 = dx * dx + dy * dy; l = np.sqrt(d2 + 900); f = np.clip((n[..., 0] * dx + n[..., 1] * dy + n[..., 2] * 30) / l * .8 + .25, 0, 1.3) * s * 1.9 / (1 + d2 / (r * r)) ** 1.5; out += col * f[..., None] * c
        ref = wet * np.exp(-((X - x) / 26) ** 2 + 0) * (Y > y) * np.exp(-(Y - y) / 170) * np.clip(.75 + mid * .16, 0, 1.2) * s; out += ref[..., None] * np.array(c) * 50
    out += wet[..., None] * (9, 9, 14); out += own; dark = 1 - .28 * step(Y, NEAR, H); return out * dark[..., None]
def smoke(out):
    for x, y, s, k in ((1322, 330, 60, .75), (1290, 40, 60, .55), (1010, 60, 34, .5)):
        n = fbm((18, 1), (7, .6), (3, .25)); up = np.clip((y - Y) / 260, 0, 1.4); d = np.abs(X - x - up * 95 - 16 * np.sin(up * 7)) / (s * (.28 + up)); a = (Y < y) * np.clip(1.15 - d, 0, 1) * step(n + .5 - d, -.4, 1.4) * k * (1 - .4 * up); out[:] = out * (1 - a[..., None]) + np.array((27, 23, 25)) * a[..., None] + (a * np.exp(-up * 7))[..., None] * (70, 28, 8)
