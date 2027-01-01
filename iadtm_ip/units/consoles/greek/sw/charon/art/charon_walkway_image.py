#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The walkway's pictures as the game takes them: what charon_walkway.py has left in pictures/walkway, a cloud and a streak of rain."""
import json, os
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__)) + "/pictures/walkway"
def cloud(w=320, h=60):
    """Torn and soft, in four steps of alpha: drawn twice as large."""
    r = np.random.default_rng(8); f = np.fft.rfft2(r.normal(size=(h * 2, w * 2))); fy, fx = np.fft.fftfreq(h * 2)[:, None], np.fft.rfftfreq(w * 2)[None]; n = sum(k * (q := np.fft.irfft2(f * np.exp(-2 * np.pi ** 2 * ((fy * s) ** 2 + (fx * s * 4) ** 2)), (h * 2, w * 2))) / q.std() for s, k in ((9, 1), (4, .5), (1.8, .25)))[:h, :w]
    Y, X = np.mgrid[:h, :w]; a = np.clip(n * .5 + .35, 0, 1) * np.sin(np.pi * (Y + .5) / h) * np.sin(np.pi * (X + .5) / w) ** .6; grain = np.array(((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))) / 16
    a = np.clip(np.floor(a * 5.2 + np.tile(grain, (h // 4 + 1, w // 4 + 1))[:h, :w] - .2), 0, 4); q = np.zeros((h, w, 4), np.uint8); q[..., :3] = (78, 68, 72); q[..., 3] = a * 34; q[a == 0] = 0; return Image.fromarray(q, "RGBA")
def rain():
    q = np.zeros((24, 20, 4), np.uint8)
    for y in range(24): q[y, int(18.5 - y * .75)] = (150, 164, 184, 255 if y > 9 else 136)
    return Image.fromarray(q, "RGBA")
def pictures():
    """{name: (picture, x, y)}"""
    at = json.load(open(f"{HERE}/where.json")); out = {n: (Image.open(f"{HERE}/{n}.png").convert("RGBA"), x, y) for n, (x, y) in at.items()}; out["cloud"] = cloud(), 0, 0; out["rain"] = rain(), 0, 0; return out
