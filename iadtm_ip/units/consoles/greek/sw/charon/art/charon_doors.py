#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The hospital's doors: two leaves each, that slide into the wall, modelled and lit like the furniture.

    charon_doors.py                          writes the pictures that the game uses into pictures/; the build only reads them

A leaf is as high as the wall and as deep. There are six kinds and three conditions: clean where nobody has been, worn, and bad on the third floor.
"""
import concurrent.futures, os, sys
import numpy as np
from PIL import Image, ImageDraw
import charon_furniture as cf
from charon_furniture import Thing, _shrunk
TALL, DEEP = 52, 24                                    # Dots: the wall's face and its top
HOW = ("clean", "worn", "bad")
KINDS = {"room": (36,), "medical": (36, 56), "lift": (32,), "vault": (36, 56), "glass": (36, 56), "exit": (56,)}       # How wide both leaves are, in units: as many dots for one leaf
cf.MATTER.update({"brushed": ((124, 130, 132), .42, 20), "veneer": ((108, 74, 46), .12, 10), "swing": ((96, 118, 124), .18, 12), "iron": ((66, 70, 74), .2, 12), "alu": ((98, 106, 110), .34, 18)})

def pane(w, h, how, kind="wired", seed=0, hue=(46, 72, 80)):
    """Glass: what is dark behind it, a streak of light, wire, and what has happened to it."""
    g = np.random.default_rng(seed + 5)
    def paint(d, _, z=6):
        for y in range(h): k = y / max(1, h - 1); d.rectangle((0, y * z, w * z, y * z + z), fill=tuple(int(v * (1.15 - .55 * k)) for v in hue) + (255,))
        for a, b in ((.18, .34), (.42, .48)): d.polygon([((w * a + h * .35) * z, 0), ((w * b + h * .35) * z, 0), ((w * b - h * .15) * z, h * z), ((w * a - h * .15) * z, h * z)], fill=tuple(int(v * 1.5 + 12) for v in hue) + (255,))
        if kind == "wired": [d.line([((x - h) * z, 0), (x * z, h * z)], fill=(20, 30, 34, 255), width=max(1, z // 3)) or d.line([(x * z, 0), ((x - h) * z, h * z)], fill=(20, 30, 34, 255), width=max(1, z // 3)) for x in range(0, w + h, 5)]
        if how == "bad":
            x, y = w * g.uniform(.35, .65), h * g.uniform(.3, .6)
            for i in range(9): t = i * .7 + g.uniform(-.2, .2); r = g.uniform(.4, 1) * max(w, h) * .6; d.line([(x * z, y * z), ((x + r * np.cos(t)) * z, (y + r * np.sin(t)) * z)], fill=(150, 168, 170, 255), width=max(1, z // 3))
    return _shrunk(6, (w, h), paint)

def leaf(kind, n, side, how):
    """Half a door. side 0: the left leaf, which meets the other one at its right edge."""
    b = Thing(n, DEEP, TALL, 40 + 7 * n + 3 * side + HOW.index(how) * 11 + 100 * list(KINDS).index(kind)); X = lambda x0, x1: (x0, x1) if side == 0 else (n - x1, n - x0); f = DEEP - 2
    def box(x0, x1, y0, y1, z0, z1, m, r=.5): x0, x1 = X(x0, x1); b.box(x0, x1, y0, y1, z0, z1, m, r)
    def rod(x, z0, z1, r=1.0, m="brushed"): x = X(x, x)[0]; b.rod((x, f + 2.6, z0), (x, f + 2.6, z1), r, m); [b.rod((x, f, z), (x, f + 2.6, z), .8, m) for z in (z0 + 1, z1 - 1)]
    def glass(x0, x1, z0, z1, kind="wired", hue=(40, 62, 70), m="dark"):
        box(x0 - 1.6, x1 + 1.6, f - 1, f + .5, z0 - 1.6, z1 + 1.6, m, .4); x0, x1 = X(x0, x1); b.sign(x0, x1, z0, z1, pane(int(x1 - x0), int(z1 - z0), how, kind, n + side + 3 * HOW.index(how), hue), f + .3, False, .15)
    # Above it runs the rail on which it hangs, in the dark of the wall
    box(0, n, 0, f, 0, TALL - 1.6, {"room": "veneer", "medical": "swing", "lift": "brushed", "vault": "iron", "glass": "alu", "exit": "alu"}[kind], .6); box(0, n, 0, f + .6, TALL - 2.2, TALL, "dark", .5); [box(0, n, y, y + 1.3, TALL - .3, TALL + .7, "steel", .4) for y in (8, 13)]
    if kind == "room":
        glass(n - 14, n - 8, 20, 44); box(1, n - 2, f - .5, f + .5, 1, 10, "brushed", .3); rod(n - 4, 17, 31); box(n - 1.3, n, f - .5, f + .4, 0, TALL - 2.4, "rubber", .3); box(5, n - 19, f - .2, f + .35, 30, 37, "cream", .3)
    elif kind == "medical":
        w = 15 if n < 50 else 22; c = (n - 3) // 2 - w // 2; glass(c, c + w, 27, 43, hue=(52, 76, 78), m="brushed"); box(1, n - 1, f - .5, f + .5, 1, 11, "brushed", .3); box(3, n - 3, f - .5, f + 1.1, 17, 20.5, "brushed", .7); box(n - 1.4, n, f - .5, f + .5, 0, TALL - 2.4, "rubber", .3)
        if n > 50: box(0, n, f - .3, f + .25, 22.5, 24, "red", .2)
    elif kind == "lift":
        [box(x, x + 9, f - .5, f + .35, 5, TALL - 6, "brushed", .35) for x in (1.5, 11.7, 21.9)]; box(0, n, f - .5, f + .8, 0, 3.6, "dark", .4); box(n - 1, n, f - .5, f + .2, 0, TALL - 2.4, "rubber", .2)
    elif kind == "vault":
        box(2, n - 2, f - .5, f + 1, 4, 22, "iron", .7); box(2, n - 2, f - .5, f + 1, 26, TALL - 5, "iron", .7); c = n // 2 - 7; glass(c, c + 13, 32, 41, "plain", (26, 34, 40), "steel")
        for i in range(3): x = X(c + 2.5 + 4 * i, c + 2.5 + 4 * i)[0]; b.rod((x, f + 1.3, 31), (x, f + 1.3, 42), .75, "steel")
        for x in (4.5, n - 4.5):
            for z in (6.5, 19.5, 28.5, TALL - 7.5): b.ball(X(x, x)[0], f + 1, z, 1.1, .9, 1.1, "steel")
        x0, x1 = X(n - 13, n - 1); b.rod((x0, f + 2.4, 24), (x1, f + 2.4, 24), 1.3, "brushed"); x = X(n - 13, n - 13)[0]; b.ball(x, f + 1.6, 24, 2.4, 1.6, 2.4, "brushed")
    else:
        glass(4, n - 4, 10, TALL - 7, "plain", (54, 88, 96) if kind == "glass" else (88, 70, 56), "alu"); box(1, n - 1, f - .5, f + .9, 24, 27.5, "alu", .5); rod(n - 7, 16, 38, 1.1); box(n - 1, n, f - .5, f + .4, 0, TALL - 2.4, "rubber", .2)
    if how == "bad":
        g = np.random.default_rng(n + side + 13 * list(KINDS).index(kind)); b.blood(float(g.uniform(.3, .7) * n), f + .5, float(g.uniform(22, 34)), 3.6 + 1.5 * side, 14, int(g.integers(0, 50)))
    return b
def name(kind, n, side, how): return f"door_{kind}_{n}_{side}_{how}.png"
def one(job):
    at, kind, n, side, how = job; cf.WEAR[0] = {"clean": 0.0, "worn": .8, "bad": 1.25}[how]; q = leaf(kind, n, side, how).draw(False)
    a = np.asarray(q)[1:1 + DEEP + TALL, 1:1 + n].copy(); a[..., 3] = 255; Image.fromarray(a, "RGBA").save(at, optimize=True); return at
def main():
    os.environ.update(OMP_NUM_THREADS="1"); here = os.path.dirname(os.path.abspath(__file__)) + "/pictures/"
    jobs = [(here + name(k, n, s, h), k, n, s, h) for k, v in KINDS.items() for n in v for h in HOW for s in (0, 1)]
    with concurrent.futures.ProcessPoolExecutor(min(6, os.cpu_count())) as pool: print(len(list(pool.map(one, jobs))), "leaves")
if __name__ == "__main__": main()
