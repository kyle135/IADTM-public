#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The hospital's signs: the makers' advertising, enamel warnings and the plates over the doors. Printed at eight times the size, made smaller, and then
worn: faded, scratched, rusty where the screws are. Each is as large as printed() and wall_face() of charon_hospital.py make it, with the same words.
charon_furniture.py writes them into pictures/. The letters are those of the fonts Liberation and DejaVu, which Debian has."""
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from charon_furniture import WEAR, name, rough, step
K = 8; FD = "/usr/share/fonts/truetype/"
FACE = {"narrow": FD + "liberation/LiberationSansNarrow-Bold.ttf", "slant": FD + "liberation/LiberationSansNarrow-BoldItalic.ttf", "sans": FD + "liberation/LiberationSans-Bold.ttf", "serif": FD + "dejavu/DejaVuSerifCondensed-Bold.ttf", "book": FD + "liberation/LiberationSerif-Bold.ttf", "bookslant": FD + "liberation/LiberationSerif-BoldItalic.ttf"}
def fit(d, box, t, face, c, most, left=True, gap=0, stroke=0, edge=None):
    """Text as large as it goes in there, at most so high; all in dots. Returns how wide it came out."""
    x0, y0, x1, y1 = [v * K for v in box]; s = int(most * K)
    while True:
        f = ImageFont.truetype(FACE[face], s); w = sum(f.getlength(ch) for ch in t) + gap * K * (len(t) - 1) if gap else f.getlength(t)
        if w <= x1 - x0 or s < 20: break
        s -= 2
    a, b = f.getbbox("H")[1], f.getbbox("H")[3]; x = x0 if left else (x0 + x1 - w) / 2; y = (y0 + y1) / 2 - (a + b) / 2
    if gap:
        for i, ch in enumerate(t): d.text((x, y), ch, font=f, fill=c[i % len(c)] if isinstance(c, list) else c, stroke_width=stroke, stroke_fill=edge); x += f.getlength(ch) + gap * K
    else: d.text((x, y), t, font=f, fill=c, stroke_width=stroke, stroke_fill=edge)
    return w / K
def ramp(w, h, a, b): t = np.linspace(0, 1, h * K)[:, None, None]; return Image.fromarray(np.broadcast_to(np.array(a) * (1 - t) + np.array(b) * t, (h * K, w * K, 3)).astype(np.uint8).copy())
def grid(im): return np.meshgrid((np.arange(im.width) + .5) / K, (np.arange(im.height) + .5) / K)
def put(im, m, c): a = np.asarray(im).astype(float).copy(); m = np.clip(np.asarray(m, float), 0, 1)[..., None]; c = np.asarray(c, float); return Image.fromarray((a * (1 - m) + c * m).clip(0, 255).astype(np.uint8))

# ---- The marks --------------------------------------------------------------------------------------------
def pill(im, cx, cy, L=13, r=6, tilt=-.35, c=((176, 34, 28), (206, 204, 192))):
    X, Y = grid(im); u, v = (X - cx) * math.cos(tilt) + (Y - cy) * math.sin(tilt), -(X - cx) * math.sin(tilt) + (Y - cy) * math.cos(tilt); d = np.hypot(np.maximum(np.abs(u) - (L - r), 0), v)
    im = put(im, np.clip((r + 1.6 - np.hypot(np.maximum(np.abs(u - .8) - (L - r), 0), v - 1.6)) / 2.4, 0, .5), (10, 26, 30)); z = np.sqrt(np.clip(1 - (d / r) ** 2, 0, 1)); light = .45 + .62 * np.clip(z * .75 - v / r * .55, 0, 1); k = np.where((u < 0)[..., None], np.array(c[0]), np.array(c[1])) * light[..., None] + 120 * (np.clip(1 - np.hypot(u / (L * .55), (v + r * .5) / (r * .16)), 0, 1) ** .7)[..., None]
    k *= np.where(np.abs(u) < .35, .6, 1)[..., None]; return put(im, d < r, k)
def dog(d, x, y, s, c, dark):
    P = lambda *q: [((x + s * a) * K, (y + s * b) * K) for a, b in q]
    d.polygon(P((-10, -11), (-5, -7), (-2, -8), (2, -8), (5, -7), (10, -11), (9, -2), (7, 3), (4, 6), (3, 10), (-3, 10), (-4, 6), (-7, 3), (-9, -2)), fill=c); d.polygon(P((-8.6, -8), (-5.5, -5.4), (-8, -2.4)), fill=dark); d.polygon(P((8.6, -8), (5.5, -5.4), (8, -2.4)), fill=dark)
    d.polygon(P((-6, -2.6), (-1.6, -.4), (-2.4, 1.2), (-5, .6)), fill=dark); d.polygon(P((6, -2.6), (1.6, -.4), (2.4, 1.2), (5, .6)), fill=dark); d.polygon(P((-2, 3.6), (2, 3.6), (0, 5.6)), fill=dark)
    d.polygon(P((-3, 7), (3, 7), (2.4, 10.4), (-2.4, 10.4)), fill=(122, 24, 22)); [d.polygon(P((q, 6.8), (q + 1.3, 6.8), (q + .65, 8.8)), fill=c) for q in (-3, -1.6, .3, 1.7)]; d.polygon(P((-.6, 10), (1.4, 10), (1, 13), (-.1, 13.4)), fill=(190, 206, 200))
def skull(d, x, y, s, c, dark):
    E = lambda a, b, p, q, f: d.ellipse([(x + s * a) * K, (y + s * b) * K, (x + s * p) * K, (y + s * q) * K], fill=f); P = lambda *q: [((x + s * a) * K, (y + s * b) * K) for a, b in q]
    E(-8, -10, 8, 5, c); d.rounded_rectangle([(x - 4.6 * s) * K, (y + 1 * s) * K, (x + 4.6 * s) * K, (y + 9.4 * s) * K], 1.6 * K * s, fill=c); E(-6.1, -4.4, -1.1, 1.2, dark); E(1.1, -4.4, 6.1, 1.2, dark); d.polygon(P((0, .8), (-1.5, 4), (1.5, 4)), fill=dark); [d.line(P((q, 5.6), (q, 9.6)), fill=dark, width=int(.55 * K * s)) for q in (-3, -1, 1, 3)]; d.line(P((-4.6, 6.4), (4.6, 6.4)), fill=dark, width=int(.35 * K * s)); d.line(P((3, -9.6), (1.6, -6.6), (3.2, -5)), fill=dark, width=int(.4 * K * s))
def flame(im, cx, foot, h, w, seed=0, hot=1.0):
    X, Y = grid(im); t = np.clip((foot - Y) / h, 0, 1.3); sway = .16 * w * np.sin(t * 5 + seed) * t; wide = w * np.sqrt(np.clip(t * 3, 0, 1)) * np.clip(1 - t, 0, 1) ** .62 * (1 + .16 * np.sin(9 * t + 2 * seed)); u = np.abs(X - cx - sway) / np.maximum(wide, .01)
    for k, c in ((1, (196, 74, 18)), (.68, (226, 138, 30)), (.38, (240, 206, 110))): im = put(im, (np.abs(X - cx - sway) < wide * k) & (t > 0) & (t < k ** .5) & (Y < foot), np.array(c) * hot)
    return im
def eye(im, x, y, s, c, iris):
    X, Y = grid(im); X, Y = (X - x) / s, (Y - y) / s; lid = (X / 12) ** 2 + (np.abs(Y) + 4.2) ** 2 / 110 < .98; inner = (X / 10.6) ** 2 + (np.abs(Y) + 4.6) ** 2 / 90 < .98; r = np.hypot(X, Y); a = np.arctan2(Y, X)
    rays = (np.abs(((a / math.pi * 8) % 1) - .5) < .17) & (r > 11.6) & (r < 15.2) & (np.abs(Y) > 3); im = put(im, rays, c); im = put(im, lid, c); im = put(im, inner, (206, 196, 166)); im = put(im, (r < 4.7) & inner, np.array(iris)[None, None] * (.7 + .5 * (np.sin(a * 17) > 0) * (r > 2))[..., None]); im = put(im, r < 2.1, (12, 12, 14)); return put(im, np.hypot(X + 1.5, Y + 1.5) < .9, (236, 234, 220))
def biohazard(im, x, y, s, c):
    X, Y = grid(im); X, Y = (X - x) / s, (Y - y) / s; m = np.zeros(X.shape, bool); cut = m.copy()
    for k in range(3): a = -math.pi / 2 + k * 2 * math.pi / 3; u, v = X - 4.6 * math.cos(a), Y - 4.6 * math.sin(a); m |= np.hypot(u, v) < 5.1; cut |= np.hypot(u - 1.75 * math.cos(a), v - 1.75 * math.sin(a)) < 3.9; cut |= (np.abs(-X * math.sin(a) + Y * math.cos(a)) < .5) & (X * math.cos(a) + Y * math.sin(a) > 0) & (np.hypot(X, Y) < 3)
    r = np.hypot(X, Y); ring = (r > 4.5) & (r < 6); m = (m & ~cut) | ring & cut; return put(im, m & ~(r < 1.1), c)

# ---- What is printed ----------------------------------------------------------------------------------------
INK = (22, 20, 20)
def advert(n, maker, big, tiny, w, left):
    h = 44; top, low = (4, 26), (27, 39)
    if maker == "crate":                                   # Lethe: gentle, cream, a pill like a sunset
        im = ramp(w, h, (186, 178, 154), (158, 148, 124)); im = put(im, grid(im)[0] < left - 3 + 2.2 * np.sin(grid(im)[1] / 44 * 3.14), (30, 78, 78)); im = pill(im, (left - 3) / 2 + .5, 22, min(13, (left - 6) / 2), 6.2); d = ImageDraw.Draw(im); kids = n == "lethe3"
        fit(d, (left + 1, *top[:1], w - 5, top[1]), big, "book", [(150, 30, 26), (26, 92, 92), (172, 110, 24), (70, 84, 120)] if kids else (142, 26, 24), 25, gap=.6 if kids else 0); d.line([((left + 1) * K, 26.3 * K), ((w - 6) * K, 26.3 * K)], fill=(30, 78, 78), width=5); fit(d, (left + 1, low[0], w - 5, low[1]), tiny, "narrow", (34, 44, 46), 9.5)
    elif maker == "crate2":                                # Lyssa: a sports brand that bites
        im = ramp(w, h, (22, 96, 96), (10, 56, 60)); X, Y = grid(im); im = put(im, ((X + Y * .6) % 26 < 9) * .22, (60, 150, 142)); d = ImageDraw.Draw(im); dog(d, left / 2 + .5, 21, 1.32, (198, 190, 164), (10, 46, 50)); fit(d, (left + 1, 4, w - 6, 26), big, "slant", (214, 206, 180), 25, stroke=3, edge=(8, 40, 44)); d.polygon([((left - 1) * K, 28 * K), ((w - 3) * K, 28 * K), ((w - 6) * K, 39 * K), ((left - 4) * K, 39 * K)], fill=(150, 62, 26)); fit(d, (left + 1, 28, w - 8, 39), tiny, "slant", (230, 220, 196), 9.5)
    elif maker == "toxic":                                 # Ker: an undertaker's card
        im = ramp(w, h, (176, 132, 30), (136, 96, 22)); d = ImageDraw.Draw(im); d.rectangle([3.4 * K, 3.4 * K, (w - 3.4) * K, 40.6 * K], outline=INK, width=6); d.rectangle([4.8 * K, 4.8 * K, (w - 4.8) * K, 39.2 * K], outline=INK, width=2); d.ellipse([(left / 2 + 1.5 - 11.5) * K, 9.5 * K, (left / 2 + 1.5 + 11.5) * K, 35.5 * K], fill=INK); skull(d, left / 2 + 1.5, 22.4, .98, (186, 146, 48), INK); fit(d, (left + 4, 6, w - 8, 26), big, "serif", INK, 21); fit(d, (left + 4, 27, w - 8, 38), tiny, "narrow", INK, 9.2)
    elif maker == "fuel":                                  # Ate: everything burns
        im = ramp(w, h, (116, 18, 16), (168, 52, 18)); X, Y = grid(im); g = np.random.default_rng(len(big))
        for i in range(w // 7): im = flame(im, 3 + 7 * i + g.uniform(-2, 2), 45, g.uniform(8, 17), g.uniform(3.5, 6), i, .62)
        im = put(im, np.clip((31 - np.abs(Y - 14)) / 60, 0, .4), (104, 14, 14)); im = flame(im, left / 2, 37, 31, 8.6, .6); d = ImageDraw.Draw(im); fit(d, (left + 1, 3, w - 6, 26), big, "slant", (236, 214, 166), 26, stroke=4, edge=(58, 8, 8)); fit(d, (left + 1, 27, w - 6, 39), tiny, "narrow", (244, 230, 196), 9.6, stroke=5, edge=(70, 12, 10))
    else:                                                  # Ara: a ministry that means well
        im = ramp(w, h, (150, 118, 74), (118, 90, 56)); X, Y = grid(im); im = put(im, (np.abs(((np.arctan2(Y - 22, X - left / 2 - 1) / math.pi * 15) % 1) - .5) < .25) * .25, (184, 152, 98)); im = eye(im, left / 2 + 1, 22, .86, (38, 30, 24), (64, 92, 84)); d = ImageDraw.Draw(im); fit(d, (left + 4, 4, w - 6, 26), big, "book", (32, 26, 22), 25, gap=1.4 if len(big) < 5 else .5); d.line([((left + 4) * K, 26.6 * K), ((w - 6) * K, 26.6 * K)], fill=(112, 30, 24), width=7); fit(d, (left + 4, 28, w - 6, 39), tiny, "narrow", (32, 26, 22), 9.5)
    return im
def warning(big, tiny, w):
    im = ramp(w, 44, (184, 138, 26), (156, 112, 22)); X, Y = grid(im); e = (Y < 5.6) | (Y > 38.4); im = put(im, e, (20, 19, 20)); im = put(im, e & ((X + Y) % 11 < 5.5), (178, 134, 30)); d = ImageDraw.Draw(im); d.polygon([(3.5 * K, 36.4 * K), (17.5 * K, 7.6 * K), (31.5 * K, 36.4 * K)], fill=INK); d.polygon([(6.6 * K, 34.6 * K), (17.5 * K, 12 * K), (28.4 * K, 34.6 * K)], fill=(186, 142, 32)); im = biohazard(im, 17.5, 27.4, .86, INK)
    d = ImageDraw.Draw(im); fit(d, (34, 6, w - 5, 27), big, "narrow", INK, 22); fit(d, (34, 27, w - 5, 38), tiny, "narrow", INK, 9.6); return im

ADVICE = {"water": ("DRINK WATER", "WE CHECKED IT ONCE"), "walk": ("WALK MORE", "RUN IF ASKED"), "sleep": ("SLEEP IS FREE", "UNTIL NOON"), "doctor": ("ASK YOUR DOCTOR", "THEN ASK ANOTHER")}
def advice(n, w):
    """Of the hospital itself: friendly, white, and a small picture in a round field."""
    big, tiny = ADVICE[n]; im = ramp(w, 44, (196, 200, 188), (172, 178, 168)); X, Y = grid(im); c = {"water": (44, 104, 138), "walk": (62, 116, 62), "sleep": (74, 70, 122), "doctor": (150, 62, 44)}[n]; im = put(im, Y > 38.6, c); x, y = 19, 20; r = np.hypot(X - x, Y - y); im = put(im, r < 14.6, c); im = put(im, (r < 13.4) & (r > 12.7), (214, 216, 204)); P = (226, 228, 216)
    d = ImageDraw.Draw(im); E = lambda a, b, p, q, f=P: d.ellipse([a * K, b * K, p * K, q * K], fill=f); L = lambda q, t, f=P: (d.line([(a * K, b * K) for a, b in q], fill=f, width=int(t * K), joint="curve"), [E(a - t / 2, b - t / 2, a + t / 2, b + t / 2, f) for a, b in q])
    if n == "water": d.polygon([(13.5 * K, 12 * K), (24.5 * K, 12 * K), (23 * K, 29 * K), (15 * K, 29 * K)], fill=P); d.polygon([(14.9 * K, 16.5 * K), (23.1 * K, 16.5 * K), (22.1 * K, 28 * K), (15.9 * K, 28 * K)], fill=(112, 168, 196)); E(17, 19, 18.4, 20.4); E(19.6, 22, 20.6, 23); E(18, 24.6, 19.2, 25.8, (70, 96, 52))      # And something in it
    elif n == "walk": E(18.4, 8.6, 22.4, 12.6); L([(20, 14.4), (18.6, 20.6)], 3.4); L([(18.8, 21), (22.2, 25), (21.6, 30.4)], 2.3); L([(18.4, 21), (16.4, 26), (12.6, 29.2)], 2.3); L([(20, 15), (23.6, 18.4), (26.6, 17.4)], 1.8); L([(19.6, 15), (15.6, 17.2), (14.4, 21)], 1.8)
    elif n == "sleep": E(11, 11.4, 27, 27.4); E(15.8, 9, 29.4, 23, c); [fit(d, (a, b, a + s, b + s), "Z", "narrow", P, s * 1.5) for a, b, s in ((20, 16, 4.4), (24, 11.4, 5.6))]
    else: d.rounded_rectangle([12.5 * K, 16 * K, 25.5 * K, 30 * K], 3 * K, fill=P); E(15, 8.4, 23, 16.8); d.rectangle([14.6 * K, 9.6 * K, 23.4 * K, 11.4 * K], fill=c); E(17.6, 8.9, 20.4, 11.7); L([(16, 17), (16, 22), (19, 24.6), (22, 22), (22, 17)], .9, (60, 66, 70)); E(18, 23.6, 20, 25.6, (60, 66, 70))
    d = ImageDraw.Draw(im); fit(d, (37, 4, w - 5, 24.5), big, "sans", (32, 60, 66), 21); fit(d, (37, 25.4, w - 5, 37.4), tiny, "sans", c, 9.4); return im
def health(n): b, t = ADVICE[n]; return worn(advice(n, max(8 * len(b), 4 * len(t)) + 44), len(b) + 3 * len(t))

# ---- What time has done to it ---------------------------------------------------------------------------------
def worn(im, seed, screws=True, hard=1.0, paper=False):
    hard *= WEAR[0]; t = WEAR[0]; w, h = im.width // K, im.height // K; a = np.asarray(im.resize((w, h), Image.LANCZOS)).astype(np.float32); X, Y = np.meshgrid(np.arange(w) + .5, np.arange(h) + .5); p = np.stack([X.ravel(), Y.ravel(), np.full(w * h, 3.3)], 1).astype(np.float32); N = lambda s, o=0: rough(p, s, seed * 1.9 + o).reshape(h, w)
    e = np.minimum.reduce([X, Y, w - X, h - Y]); edge = np.exp(-e / 3.2); a *= (1.06 - .26 * t + .30 * t * N(22))[..., None]; a += (a.mean(-1, keepdims=True) * .95 - a) * (.30 * t * step(N(15, 4), .4, .7))[..., None]                 # Dirty here, faded there
    a *= (1 - .34 * t * step(N((3, 14, 3), 8), .55, .8) * step(Y, 2, 20))[..., None]; a *= (1.1 - .22 * Y / h)[..., None]
    bare = step(N(3.2, 12) + .30 * edge, .74, .84) * .8 * hard; a += (np.array((112, 108, 98) if not paper else (150, 142, 122)) * (.8 + .3 * N(4, 2))[..., None] - a) * bare[..., None]
    rust = edge * .5; spots = [(4, 4), (w - 4, 4), (4, h - 4), (w - 4, h - 4)] if screws else []
    for x, y in spots: d = np.hypot(X - x, Y - y); rust = np.maximum(rust, np.exp(-d / 3)); rust = np.maximum(rust, np.exp(-np.abs(X - x) / 1.1) * np.exp(-np.maximum(Y - y, 0) / 9) * (Y > y) * .85)
    m = step(rust + .75 * N(5, 20), .72, 1.1) * .85 * hard; a += (np.array((92, 48, 24)) * (.6 + .7 * N(2.5, 6))[..., None] - a) * m[..., None]
    g = np.random.default_rng(seed + 50)
    for _ in range(int(w / 45 * hard) + (t > 0)): x, y, t, L = g.uniform(4, w - 4), g.uniform(4, h - 4), g.uniform(-.9, .9), g.uniform(5, 18); u, v = (X - x) * math.cos(t) + (Y - y) * math.sin(t), -(X - x) * math.sin(t) + (Y - y) * math.cos(t); a += 34 * ((np.abs(u) < L / 2) * np.clip(1 - np.abs(v) / .8, 0, 1))[..., None]
    a[0] = a[0] * .5 + 84; a[:, 0] = a[:, 0] * .6 + 56; a[-1] *= .42; a[:, -1] *= .5; a[1] = a[1] * .85 + 20
    for x, y in spots: d = np.hypot(X - x, Y - y); a = np.where((d < 1.6)[..., None], np.array((124, 120, 110)) * (1.15 - .3 * (X + Y - x - y + 2) / 3)[..., None], a); a[int(y), int(x)] = (36, 32, 30)
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))
def poster(n, ads, warn, marks):
    """As charon_hospital.printed()."""
    if n in warn: b, t = warn[n]; w = max(8 * len(b), 4 * len(t)) + 40; return worn(warning(b, t.replace("  ", ", "), w), len(b) + len(t))
    maker, b, t = ads[n]; m = 2 * len(marks[maker][3].split()[0]); w = max(8 * len(b), 4 * len(t)) + m + 16; return worn(advert(n, maker, b, t.replace("  ", ". "), w, m + 11), len(b) * 3 + len(t), screws=maker != "crate", hard=.75, paper=maker == "crate")
def plate(t, m):
    """A door's name, 15 dots high: white enamel, letters in the floor's colour; red is where it costs money."""
    w = 8 * len(t) + 6; im = ramp(w, 15, (182, 180, 166), (150, 148, 134)); d = ImageDraw.Draw(im); c = (20, 78, 78) if m == "teal" else (130, 26, 24); d.rounded_rectangle([1.1 * K, 1.1 * K, (w - 1.1) * K, 13.9 * K], 10, outline=c, width=6); fit(d, (3.5, 2, w - 3.5, 13), t, "narrow", c, 12.6, False, gap=.9); return worn(im, len(t) * 7 + ord(t[0]), False, .6)
def order():
    """On a lift that isn't going anywhere."""
    im = ramp(60, 34, (184, 138, 26), (150, 106, 22)); X, Y = grid(im); e = (X < 3) | (Y < 3) | (X > 57) | (Y > 31); im = put(im, e, (20, 19, 20)); im = put(im, e & ((X + Y) % 8 < 4), (178, 134, 30)); d = ImageDraw.Draw(im); fit(d, (5, 4, 55, 17), "OUT OF", "narrow", INK, 15, False, gap=.6); fit(d, (5, 16, 55, 30), "ORDER", "narrow", (126, 24, 20), 17, False, gap=.6); return worn(im, 77, hard=.7)
def way():
    """A lit door of two halves with an arrow over it, as at the walkway's end."""
    im = Image.new("RGB", (72, 48), (58, 66, 68)); d = ImageDraw.Draw(im); d.rectangle((0, 0, 71, 47), outline=(22, 26, 28)); d.rectangle((8, 13, 63, 47), fill=(30, 34, 38))
    for x in (11, 37): [d.line((x, 15 + k, x + 23, 15 + k), fill=tuple(int(c * (1.06 - .008 * k)) for c in (176, 186, 164))) for k in range(33)]; d.rectangle((x, 15, x + 23, 47), outline=(54, 62, 62)); d.line((x, 32, x + 23, 32), fill=(54, 62, 62))
    d.rectangle((16, 2, 55, 11), fill=(20, 44, 34)); d.line((22, 6, 44, 6), fill=(150, 220, 170), width=3); d.polygon([(43, 2), (50, 6), (43, 10)], fill=(150, 220, 170)); return im
def write(here):
    import charon_hospital as gh, charon_people as gp; import charon_furniture as cf; n = 0
    for t, end in ((1.0, ""), (0.0, "_clean")):
        cf.WEAR[0] = t
        for k in (*gh.ADS, *gh.WARN): p = poster(k, gh.ADS, gh.WARN, gp.MAKERS); assert p.size == gh.printed(k).size; k in gh.WARN and not t or p.save(f"{here}/{name('sign', k)}{end}.png", optimize=True); n += 1
        for k in ADVICE: health(k).save(f"{here}/{name('sign', k)}{end}.png", optimize=True); n += 1
        for v, m in dict.fromkeys(q[2:] for q in gh.SIGNS if q[2]): plate(v, m).save(f"{here}/{name('plate', v)}{end}.png", optimize=True); n += 1
    cf.WEAR[0] = 1.0
    way().save(f"{here}/sign_way.png", optimize=True); way().save(f"{here}/sign_way_clean.png", optimize=True); n += 2
    order().save(f"{here}/order.png", optimize=True); print(n + 1, "signs")
