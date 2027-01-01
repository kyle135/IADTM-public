#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The hospital's light: lamps in the rooms, more of them broken on the way up, windows with the burning city behind them, and soft shadows.

On the floors and walls it is painted, in colours of their own with a fine pattern between two of them, so it takes the sprite engine no more time than before.
Whoever stands there, and the furniture, is tinted by the engine with what table() says. The basement is left out: it has its own darkness (in_the_dark() in charon.c).
"""
import numpy as np
from PIL import Image
import charon_hospital as gh, charon_scene as gs
K = gs.K; COLORS = 180; CELL = 8                       # Units between two places of the table
H, W = gh.LH, gh.LW
DIM = {0: (.54, .57, .60), 1: (1, 1, 1), 2: (.50, .50, .56), 3: (.46, .44, .50)}                       # Where no lamp reaches, by floor
DEAD = (.05, 0, .22, .30)                              # How many lamps are broken
COLD, WARM, GREEN, FIRE, SCREEN = (.94, 1.02, 1.04), (1.25, 1.0, .68), (.62, 1.15, .85), (1.6, .72, .26), (.7, .9, 1.35)
MOOD = {"kitchen": (WARM, 1.0), "canteen": (WARM, .8), "morgue": ((.74, .95, 1.2), .62), "xray": ((.62, .86, 1.25), .6), "theatre": ((1.08, 1.1, 1.06), .95), "theatre2": ((1.15, 1.1, 1.05), 1.1), "director": (WARM, .9), "lounge": (WARM, .8),
        "nursery": ((1.05, .9, 1.1), .55), "cells": (COLD, .4), "naps": ((.7, .8, 1.25), .5)}
GLOWS = ("monitor", "machine", "tv", "screen", "film", "xray")                                         # What gives light itself isn't dark
def lamps():
    """x, y, how far, how much, its colour, and the room that it doesn't shine out of."""
    g = np.random.default_rng(3); q = []
    for n, (x0, y0, x1, y1, _) in gh.ROOMS.items():
        f = y0 // gh.FLOOR; c, s = MOOD.get(n, (COLD, .58)); N = max(1, round((x1 - x0) / (118 if x1 - x0 > 400 else 110))); low = y1 - y0 < 120
        for i in range(N):
            if g.random() >= DEAD[f] and f != 1: q.append((x0 + (x1 - x0) * (i + .5) / N, (y0 + y1) / 2 - (4 if low else 10), 62 if low else 70, s, c, (x0, y0 - 30, x1, y1)))
    q += [(x, foot + 16, 46, .75, FIRE, None) for x, w, foot in gh.WINDOWS if foot > gh.TWO] + [(x, y + 14, 40, .5, GREEN, None) for x, y in gh.WAYS]
    for n, a, x, y in gh.FURNITURE:
        if y // gh.FLOOR != 1 and n in ("machine", "monitor", "tv"): q.append((x, *{"machine": (y + 10, 30, .5, (.8, 1.0, 1.3)), "monitor": (y + 8, 24, .4, GREEN), "tv": (y + 14, 34, .55, SCREEN)}[n], None))
    return q
def light():
    L = np.zeros((H, W, 3), np.float32); Y, X = np.mgrid[:H, :W].astype(np.float32)
    for f, c in DIM.items(): L[f * gh.FLOOR:(f + 1) * gh.FLOOR] = c
    for x, y, r, s, c, box in lamps():
        x0, y0, x1, y1 = (int(v) for v in (x - 3 * r, y - 3 * r, x + 3 * r, y + 3 * r))
        if box: x0, y0, x1, y1 = max(x0, int(box[0]) - 4), max(y0, int(box[1])), min(x1, int(box[2]) + 4), min(y1, int(box[3]) + 4)
        f = int(y) // gh.FLOOR * gh.FLOOR; q = np.s_[max(f, y0):min(f + gh.FLOOR, y1), max(0, x0):x1]; d = np.hypot(X[q] - x, (Y[q] - y) * 1.25) / r; L[q] += (s * .9 * np.exp(-d ** 2.2))[..., None] * np.array(c, np.float32)
    m = L.max(-1, keepdims=True); return L * np.where(m < .9, 1, (.9 + .35 * (1 - np.exp((.9 - m) / .35))) / m).astype(np.float32) ** (np.arange(H)[:, None, None] // gh.FLOOR != 1)            # Where several meet, it isn't glaring
def soft(a, k):
    for _ in range(2):
        for ax in (0, 1): c = np.cumsum(np.pad(a, [(k, k) if i == ax else (0, 0) for i in range(2)], mode="edge"), ax); n = a.shape[ax]; a = (np.take(c, range(2 * k, 2 * k + n), ax) - np.take(c, range(n), ax)) / (2 * k)
    return a
def shadows():
    """Below and to the right of what stands, and below the walls."""
    S = np.zeros((H, W))
    for n, a, x, y in gh.FURNITURE:
        if n in ("curtain", "screen", "stall", "tv", "drip"): continue
        w = gh.thing(n, *a).width / 4; d = {"bed": 36, "table": 30, "desk": 18, "sofa": 18, "coffee": 14}.get(n, 12); S[max(0, int(y - d - 1)):int(y + 6), max(0, int(x - w - 1)):int(x + w + 8)] = .62
    for a, b, y in gh.ACROSS: S[y + 12:y + 25, a:b] = np.maximum(S[y + 12:y + 25, a:b], .5)
    for x, y0, y1, _ in gh.DOWN: S[y0:y1, x + 6:x + 18] = np.maximum(S[y0:y1, x + 6:x + 18], .4)
    return soft(S, 5)
L = light(); painted = {}                              # Pictures with light on them, before they get their colours
def ground():
    a = np.asarray(gh.GROUND).astype(np.float32); big = lambda q: np.kron(q, np.ones((K, K, 1), np.float32)); return a * big(L) * (1 - .62 * big(shadows()[..., None].astype(np.float32)))
def tint(x, y, glows=False):
    """What the engine multiplies the colours of what stands there with: 80 in hex is as it is."""
    x, y = int(np.clip(x, 0, W - 1)), int(np.clip(y, 0, H - 1)); q = np.clip(L[y, x] * .92 + .06, .9 if glows else .3, 1.15) if y // gh.FLOOR != 1 else np.ones(3); return int.from_bytes(bytes(round(128 * v) for v in q), "big")
def table(): return [tint(x + CELL / 2, y + CELL / 2) for y in range(0, H, CELL) for x in range(0, W, CELL)]
def wall(im, px, py, foot, across):
    """A wall's picture, whose corner is at the texel px, py. One from left to right has the light of the floor in front of it."""
    a = np.asarray(im).astype(np.float32).copy(); h, w = a.shape[:2]; yy, xx = np.mgrid[:h, :w]; u = np.clip((px + xx) // K, 0, W - 1); v = np.full_like(u, int(min(foot + 6, H - 1))) if across else np.clip((py + yy) // K, 0, H - 1); q = L[v, u]
    a[..., :3] *= np.where((v // gh.FLOOR == 1)[..., None], 1, np.clip(q * .92, 0, 1.15)); return a
def finish(pictures):
    """All that has light on it, {number: array with its opacity}, in so many colours that one set of the palette has room for them."""
    some = np.concatenate([a[1::3, 1::3][a[1::3, 1::3, 3] > 127][:, :3] for a in pictures.values()]); n = len(some) // 1024 * 1024; pal = Image.fromarray(np.clip(some[:n].reshape(-1, 1024, 3), 0, 255).astype(np.uint8)).quantize(COLORS, method=0, kmeans=1, dither=0)
    b = np.array(((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))) / 16 - .47; out = {}
    for i, a in pictures.items():
        h, w = a.shape[:2]; q = np.clip(a[..., :3] + np.tile(b, (h // 4 + 1, w // 4 + 1))[:h, :w, None] * 7, 0, 255).astype(np.uint8); c = np.asarray(Image.fromarray(q).quantize(palette=pal, dither=0).convert("RGB")); out[i] = Image.fromarray(np.dstack([c, np.where(a[..., 3] > 127, 255, 0).astype(np.uint8)]), "RGBA")
    return out
