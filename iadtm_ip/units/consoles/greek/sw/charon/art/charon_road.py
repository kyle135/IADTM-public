#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Level 2 of Charon, the road: charon_road.py <out directory> draws it whole.

It is only the beginning of the end: most windows are lit, the pharmacy and the diner are open, and one house burns. Behind the
roofs runs the raised railway, and a bridge carries a line of it over the street. What moves on its own has its own picture: the
carriages, that pass between the city and the roofs, and the bridge, that is seen through while he is under it.

All is in dots, two to a unit of the map; the sheet is charon_street.W by H of them.
"""
import math, os, sys
os.environ.setdefault("HI", "2")
import numpy as np
from PIL import Image
import charon_street as st, charon_vehicles as gc
W, H, WALL, KERB, NEAR, X, Y = st.W, st.H, st.WALL, st.KERB, st.NEAR, st.X, st.Y
RAIL = 96                                             # Where the wheels of a train are
BRIDGE = 1000, 1168                                   # From x to x
HOUSES = (0, 372, 140), (392, 770, 196), (800, 984, 140), (1184, 1450, 140), (1470, 1830, 196), (1850, 2080, 140)      # From, to, how high the front is
ROOF = {140: 44, 196: 40}
CARS = ("ambulance", 180, 690, 446, 0), ("army", 180, 1330, 612, 0), ("ambulance", 0, 1700, 450, 1), ("government", 0, 300, 590, 0), ("taxi", 0, 1010, 608, 0)      # Kind, how far it is turned, where its middle is, and 1 for a burnt one
FIRES = (1586, 172), (1654, 172)                      # Windows
LAMPS = 200, 780, 1210, 1840
COLORS = 150

def front():
    s = st; o = WALL - 196; flat = lambda h: np.full(W, float(WALL - h)); mask = np.zeros((H, W), bool)
    def row(m, x, step, y, w, h, *how): [s.window(m, x + step * i, y + o, w, h, k) for i, k in enumerate(how)]
    m = s.wall(0, 372, "brick", flat(140), (104, 62, 50)); mask |= m; row(m, 24, 70, 64, 36, 26, "lit", "dark", "lit", "lit", "dark")
    s.shop(m, 22, 158, 122 + o, (178, 214, 196)); s.doorway(m, 200, 114 + o, 40); s.shutter(m, 244, 352, 122 + o, False); s.neon(90, 97 + o, "PHARMACY", 15, (70, 210, 150))
    m = s.wall(392, 770, "stone", flat(196), (98, 97, 95)); mask |= m; row(m, 410, 60, 12, 44, 34, "lit", "dark", "lit", "dark", "lit", "dark"); row(m, 410, 60, 70, 44, 34, "dark", "lit", "dark", "glass", "boards", "lit")
    s.doorway(m, 582, 130 + o, 70); s.shutter(m, 414, 524, 132 + o, False); s.shutter(m, 640, 750, 132 + o)
    m = s.wall(800, 984, "brick", flat(140), (88, 60, 52)); mask |= m; row(m, 816, 56, 64, 34, 26, "glass", "boards", "dark"); s.shutter(m, 814, 912, 120 + o); s.doorway(m, 948, 114 + o, 40)
    m = s.wall(1184, 1450, "brick", flat(140), (92, 66, 58)); mask |= m; row(m, 1200, 66, 64, 38, 26, "dark", "lit", "lit", "dark")
    s.shop(m, 1204, 1364, 122 + o, (236, 190, 112)); s.doorway(m, 1410, 114 + o, 40); s.neon(1284, 97 + o, "DINER", 15, (240, 86, 60))
    m = s.wall(1470, 1830, "brick", flat(196), (90, 56, 46)); mask |= m; row(m, 1488, 68, 22, 36, 50, "glass", "burnt", "fire", "fire", "burnt")
    s.shutter(m, 1490, 1610, 112 + o); s.doorway(m, 1654, 108 + o, 40); s.shutter(m, 1698, 1812, 112 + o)
    m = s.wall(1850, 2080, "stone", flat(140), (94, 92, 92)); mask |= m; row(m, 1866, 62, 64, 44, 28, "lit", "dark", "boards"); s.shop(m, 1870, 1970, 132 + o, (226, 206, 160)); s.doorway(m, 2022, 126 + o, 56)
    return mask

def girder(w, h):
    y, x = np.mgrid[0:h, 0:w]; a = np.array((58, 62, 66)) + st.fine[:h, :w, None] * 5; a[(y < 3) | (y > h - 4)] *= 1.4; k = x % 44; a[(np.abs(k - y / h * 44) < 1.7) | (np.abs(44 - k - y / h * 44) < 1.7)] *= .5; a[k < 2] *= .55
    q = st.step(st.noise(8)[:h, :w], .6, 1.8)[..., None] * .7; return a * (1 - q) + np.array((98, 54, 32)) * q
def track(h, w):
    """Seen from above, as long as h: sleepers, and two rails."""
    y, x = np.mgrid[0:h, 0:w]; a = np.array((40, 39, 42)) + st.fine[:h, :w, None] * 7; a[y % 14 < 6] = a[y % 14 < 6] * .4 + np.array((44, 34, 26)); a[(np.abs(x - w * .3) < 2) | (np.abs(x - w * .7) < 2)] = (138, 140, 144); a[(np.abs(x - w * .3 - 3) < 1) | (np.abs(x - w * .7 - 3) < 1)] *= .5; e = np.minimum(x, w - 1 - x); a[e < 9] = np.array((76, 80, 84)) + st.fine[:h, :w, None][e < 9] * 5; a[(e >= 8) & (e < 11)] = (24, 24, 28); a[e < 2] *= 1.3; return a
def carriage(burn, k=0):
    """One of a train, 208 by 66: its roof, then its side with seven windows. On fire: what is behind them, for the k-th picture."""
    w, h, top = 208, 66, 12; y, x = np.mgrid[0:h, 0:w]; a = np.array((92, 98, 104)) + st.fine[:h, :w, None] * 4; a[y < top] = np.array((112, 116, 120)) + st.fine[:h, :w, None][y < top] * 4; a[(y > 4) & (y < 8)] *= .85; a[y == top] = (44, 46, 52); v = y - top; r = np.random.default_rng(k + 7)
    a[(v > 34) & (v < 39)] = (150, 52, 40); a[v > 48] = (26, 26, 30)
    for i in range(7):
        q = (x > 10 + 28 * i) & (x < 32 + 28 * i) & (v > 9) & (v < 30); a[(x > 8 + 28 * i) & (x < 34 + 28 * i) & (v > 7) & (v < 32)] = (44, 46, 52)
        if burn: n = np.sin(x * .5 + k * 1.6 + i) + np.sin(v * .45 + x * .2 - k * 1.6) + r.normal(0, .3, x.shape); f = np.clip((v - 5) / 25 + n * .2, 0, 1)[..., None]; a[q] = (f * (255, 138, 38) + f ** 3 * (0, 90, 70) + (24, 8, 4))[q]
        else:
            a[q] = (232, 206, 140) if i != 4 else (30, 34, 42)
            if i in (1, 2, 5): a[q & (np.abs(x - 21 - 28 * i) < 4 + (v > 22) * 3) & (v > 15)] = (40, 32, 30)
    if burn: a[y < top] *= .5; a[(v > 31) & (v < 47)] *= .6
    return a

def layers():
    """{name: its picture, where its corner is}: city, houses and ground lie one before the other."""
    s = st; s.road(); s.paving(WALL, KERB); s.paving(NEAR, H); s.kerb(KERB - 9, True); s.kerb(NEAR - 9, False); s.mix((Y >= WALL) & (Y < WALL + 14), (20, 18, 19), .5); mask = front(); s.rubble(1620, 346, 60, 10, 40, .7)
    r = np.random.default_rng(3); [s.rubble(1650 + r.normal() * 150, r.uniform(KERB, NEAR), 9, 5, 1, .4) for _ in range(34)]
    s.lamps.extend((x + 28, KERB + 40, 135, .8, (1.25, 1.0, .62)) for x in LAMPS); s.fires.append((1640, 458, 120, 1.3)); g = Y >= WALL; s.wet[g] = np.maximum(s.wet[g], .16); o = s.light()
    n = 200; up = np.zeros_like(o); up[WALL:WALL + n] = (o * mask[..., None])[WALL - n:WALL][::-1]; up = np.stack([s.blur(up[..., k], (7, 2.2)) for k in range(3)], -1)                                # The fronts once more, in the wet
    gloss = np.clip(.2 + s.wet * .55 + s.mid * .05, 0, .8) * np.exp(-np.clip(Y - WALL, 0, None) / 150); o[g] = (o * (1 - gloss[..., None] * .25) + up * gloss[..., None] * 1.15)[g]
    e = s.step(np.minimum(X - BRIDGE[0] + 14, BRIDGE[1] + 14 - X), 0, 16) * g; o *= (1 - .52 * e)[..., None]
    for x in LAMPS:                                       # Posts, on the pavement
        p = (np.abs(X - x) < 2) & (Y > WALL - 74) & (Y < KERB - 4) | (np.abs(X - x) < 4) & (Y > KERB - 16) & (Y < KERB - 3) | (np.abs(Y - WALL + 74) < 1.8) & (X >= x - 1) & (X < x + 26); o[p] = (46, 48, 53); o[(np.abs(Y - WALL + 71) < 3) & (np.abs(X - x - 28) < 9)] = (66, 68, 72); o[(np.abs(Y - WALL + 67) < 2) & (np.abs(X - x - 28) < 8)] = (255, 226, 160)
    top = np.zeros((H, W), bool)                         # Roofs, and the alleys between
    for x0, x1, h in HOUSES:
        y1 = WALL - h; y0 = y1 - ROOF[h]; q = (X >= x0) & (X < x1) & (Y >= y0) & (Y < y1); top |= q; o[q] = (np.array((44, 45, 50)) + (s.fine * 5 + s.mid * 4)[..., None])[q]; o[q & (Y > y1 - 5)] = (78, 80, 84); o[q & (Y == y1 - 5)] = (24, 24, 28); o[q & (Y < y0 + 2)] = (26, 26, 31)
        for k, (w, d, c) in enumerate(((44, 20, (84, 88, 92)), (30, 30, (92, 64, 46)), (56, 22, (76, 80, 86)))):
            x = x0 + (x1 - x0) * (k * .33 + .1); b = q & (X >= x) & (X < x + w) & (Y >= y0 + 6) & (Y < y0 + 6 + d); o[b] = (np.array(c) * (.62 + .1 * s.fine)[..., None])[b]; o[b & (Y < y0 + 14)] = np.array(c) * .95; o[b & ((X if k == 1 else Y) % 6 < 1) & (Y >= y0 + 14)] *= .6; o[q & (X >= x + w) & (X < x + w + 5) & (Y >= y0 + 12) & (Y < y0 + 8 + d)] *= .5
    alley = ~mask & ~top & (Y < WALL) & (Y >= 150); o[alley] = (np.array((22, 21, 27)) + (s.mid * 2)[..., None])[alley]; o[alley & (Y > WALL - 40) & (X % 6 < 1)] = (52, 54, 62); o[alley & (np.abs(Y - WALL + 38) < 1.5)] = (52, 54, 62)
    house = np.dstack([o, (mask | top | alley) * 255.0])
    c = np.zeros((150, W, 3)); c[:] = (30, 33, 46); yy, xx = Y[:150], X[:150]; c += np.linspace(0, 1, 150)[:, None, None] * np.array((26, 18, 14)); r = np.random.default_rng(9)          # The city, in low cloud
    for far in range(3):
        x = -20
        while x < W:
            w, t = int(r.uniform(46, 110)), int(r.uniform(-20, 60) + 14 * far); b = np.array((25, 28, 40)) * (.8 + .15 * far) + (2 - far) * np.array((8, 9, 12)); q = (xx >= x) & (xx < x + w) & (yy >= t); c[q] = b; on = r.random((20, 20)); lit = q & ((xx - x) % 9 > 4) & ((yy - t) % 11 > 5) & (on[np.clip((yy - t) // 11, 0, 19).astype(int), np.clip((xx - x) // 9, 0, 19).astype(int)] < .3); c[lit] = np.array((186, 150, 90)) * r.uniform(.6, .95); x += w + int(r.uniform(2, 40))
        c = c * .82 + np.array((46, 48, 60)) * .18
    v = s.noise(18, 9)[:150]; a = np.clip(v * .25 + .16, 0, .6)[..., None]; c = c * (1 - a) + np.array((64, 68, 82)) * a
    c[RAIL:RAIL + 24] = girder(W, 24); c[RAIL - 2:RAIL + 1] = (120, 122, 126); c[RAIL + 24:] = (20, 20, 26); q = (xx % 150 < 14) & (yy >= RAIL + 24); c[q] = (54, 56, 60)
    out = {"city": (c, 0, 0), "house": (house[RAIL:WALL], 0, RAIL), "ground": (o[WALL:], 0, WALL), "bridge": (track(H - RAIL, BRIDGE[1] - BRIDGE[0]) * (.74, .78, .88), BRIDGE[0], RAIL), "train": (carriage(False), 0, 0), **{f"burn{k}": (carriage(True, k), 0, 0) for k in range(4)}}
    out["house"] = out["house"][0], 0, RAIL
    for n, (kind, turn, x, y, on) in enumerate(CARS):
        p, foot = gc.draw(kind, turn, bool(on)); b = p.getbbox(); a = np.asarray(p.crop(b), float).copy(); a[..., :3] *= .8; out[f"car{n}"] = a, x - p.width // 2 + b[0], y - round(foot) + b[1]
        u, v = np.arange(W)[None], np.arange(H - WALL)[:, None]; d = np.hypot((u - x) / (gc.LONG[kind] * gc.SCALE * .53), (v + WALL - y - 7) / 44); g = out["ground"][0]; g[..., :3] = g[..., :3] * (1 - .62 * np.clip((1.12 - d) * 2.6, 0, 1))[..., None]      # Its shadow
    cars = {n: (Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA"), *at) for n, (a, *at) in out.items() if n.startswith("car")}; return {**fitted({n: q for n, q in out.items() if n not in cars}), **cars}          # These have all colours there are

def fitted(out):
    """All of them in the same few colours."""
    flat = {n: np.clip(np.nan_to_num(a), 0, 255).astype(np.uint8) for n, (a, *_) in out.items()}; one = np.concatenate([a[..., :3][a[..., 3] > 127] if a.shape[2] == 4 else a.reshape(-1, 3) for a in flat.values()])
    r = np.random.default_rng(1); few = np.concatenate([r.permutation(one)[:360000], np.repeat(np.concatenate([flat[n][..., :3].reshape(-1, 3) for n in ("train", "burn0")]), 6, 0)]); few = few[:len(few) // 600 * 600]; pal = Image.fromarray(few.reshape(-1, 600, 3), "RGB").quantize(COLORS, dither=0); done = {}
    for n, a in flat.items(): q = np.asarray(Image.fromarray(a[..., :3].copy(), "RGB").quantize(palette=pal, dither=0).convert("RGB")); done[n] = Image.fromarray(np.dstack([q, a[..., 3] if a.shape[2] == 4 else np.full(a.shape[:2], 255, np.uint8)]), "RGBA"), *out[n][1:]
    return done

def main():
    L = layers(); im = Image.new("RGBA", (W, H))
    def put(n, x=None): p, x0, y0 = L[n]; im.alpha_composite(p, (x0 if x is None else x, max(0, y0)))
    put("city"); [im.alpha_composite(L["burn1" if i in (2, 3, 6) else "train"][0], (60 + 212 * i, RAIL - 66)) for i in range(8)]; put("house"); put("ground"); [put(f"car{n}") for n in range(len(CARS))]; put("bridge"); im.convert("RGB").save(sys.argv[1] + "/road_level.png"); print(im.size)
if __name__ == "__main__": main()
