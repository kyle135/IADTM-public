#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The pictures of the rides over the Styx as the game takes them: what is in pictures/river, and where it stands. The sky, the columns and the shore are the triangle engine's."""
import json, math, os
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__)) + "/pictures/river"
ORDER = ("cloud", "under", "mist", "water", "glitter", "lily", "mirror", "boat", "man", "side", "oar", "bank", "flower", "fly", "ring", "wilt", "pool", "halo", "core", "sign", "lamp")
GLOWS = (26.9, 6.2, 7.5), (22.2, 3.6, 4.2)           # How far away what runs falls in, how far along the water round it glows, and how far away from there and towards him, in metres
def white(a, x, y):
    """White, as thick as a says in the 16 steps that the sprites have, a little uneven so that no step shows as a rim; without an empty edge. And where it goes."""
    n = np.floor(np.clip(a, 0, 1) * 16 + np.random.default_rng(1).random(a.shape) * .999 * (a > .004)); v, u = np.nonzero(n); v0, v1, u0, u1 = v.min(), v.max() + 1, u.min(), u.max() + 1; n = n[v0:v1, u0:u1]
    return Image.fromarray(np.dstack((np.full((*n.shape, 3), 255), n * 255 / 16)).astype(np.uint8), "RGBA"), x + int(u0), y + int(v0)
def later(names):
    """What only the second ride has. Wilted flowers: the others, bent, in their own colours, for the game tints them. And the water's glow, in white for the same reason:
    a pool that lies as flat as the river, in eight pictures in which its rings run outward, its bright middle, and the air's glow above it."""
    at = json.load(open(f"{HERE}/where.json")); out = []
    for k in range(6):
        p = np.asarray(names[f"flower{k}_0"]); h, w = p.shape[:2]; q = np.zeros((h, w + 15, 4), np.uint8)
        for y in range(h): d = int(14 * (1 - y / h) ** 2.2); q[min(h - 1, y + int(8 * (1 - y / h))), d:d + w] = p[y]
        out.append((f"wilt{k}", Image.fromarray(q, "RGBA"), *at[f"flower{k}_0"]))
    for g, (z, rx, rz) in enumerate(GLOWS):
        line = 236 + 1568 / z; top, end = int(236 + 1568 / (z + rz)), int(236 + 1568 / (z - rz)) + 1; half = int(rx * 640 / (z - rz * .3)) + 2; y, x = np.mgrid[top:end, -half:half + 1]; d = 1568 / (y - 236.); q = np.hypot(x * d / 640 / rx, (d - z) / rz); f = np.clip(1 - q, 0, 1) ** 1.25; y0 = top - round(line)
        wave = (np.sin(y * 2.1 + np.sin(x * .045 + y) * 2.2) > .55) * (f > .04) * .20 * np.clip(f * 3, 0, 1)
        for k in range(8): out.append((f"pool{8 * g + k}", *white(np.minimum(f * (.82 + .30 * (.5 + .5 * np.cos(q * 19 - k * math.pi / 4))) + wave, .92), -half, y0)))
        out.append((f"core{g}", *white(np.clip(f * 1.5 - .55, 0, 1) * .9, -half, y0)))
        r = int(rx * 9); y, x = np.mgrid[-2 * r:1, -2 * r:2 * r + 1]; out.append((f"halo{g}", *white(.30 * np.exp(-(x / r) ** 2 - (y / r) ** 2) * (1 - np.hypot(x, y) / r / 2).clip(0, 1) ** .3, -2 * r, -2 * r)))
    for n, rx, ry, a, y0 in (("lamp0", 84, 50, .46, -90), ("lamp1", 56, 22, .40, 30)): y, x = np.mgrid[-ry:ry + 1, -rx:rx + 1]; out.append((n, *white(a * np.clip(1 - (x / rx) ** 2 - (y / ry) ** 2, 0, 1) ** 1.6, 80 - rx, y0 - ry)))       # What the boat's sign lights up: what is around it, and the water
    return out
def pictures():
    """[(name, picture, x, y)], those of a kind one after another."""
    at = json.load(open(f"{HERE}/where.json")); kind = lambda n: n.rstrip("0123456789_"); num = lambda n: [int(v) for v in n[len(kind(n)):].split("_") if v]
    there = [(n, Image.open(f"{HERE}/{n}.png").convert("RGBA"), *at[n]) for n in at]; return sorted(there + later({n: p for n, p, _, _ in there}), key=lambda q: (ORDER.index(kind(q[0])), num(q[0])))
def places(): return json.load(open(f"{HERE}/places.json"))
def tables(say, first):
    """first: {kind: the number of its first picture}"""
    p = places(); row = lambda q: "{ " + ", ".join("{ " + ", ".join(map(str, v)) + " }" for v in q) + " }"
    say("/* The first crossing: its pictures; of a cloud where it is at the start, and how much the camera's way and the time move it, of 65536 */")
    say("enum { " + ", ".join(f"E_DAWN_{k.upper()} = {v}" for k, v in first.items()) + f", DAWN_VIEWS = {p['views']} }};")
    say(f"static const s32 DAWN_CLOUD[][3] = {row(p['clouds'])};"); say("/* Lilies: 1/512 m along, its step, the row and which; flowers: along, which, how far up; the water's bands: their steps */")
    say(f"static const s32 DAWN_LILY[][4] = {row(p['lilies'])};"); say(f"static const s16 DAWN_FLOWER[][3] = {row(p['flowers'])};"); say("static const s32 DAWN_PACE[] = { " + ", ".join(map(str, p["pace"])) + " };")
    say("static const s16 DAWN_AT[][2] = { " + ", ".join(f"{{ {x}, {y} }}" for _, _, x, y in pictures()) + " };")
