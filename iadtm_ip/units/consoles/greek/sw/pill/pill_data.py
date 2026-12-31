#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What sw/pill/pill.c needs: pill_data.py <out directory> writes pill_shapes.h, the shapes and tables, pill_data.h and art.bin for the DDR, the figure and its shadow.

The pills are those of units/graphics/triangle_engine/scripts/triangle_engine_scenes.py, without the label."""
import math, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../charon/art")); os.environ.update(LEVEL="charon_hospital", HI="2")
import numpy as np
from PIL import Image
import charon_people as gp
BASE = 0x04040000

def pill(around, rings):
    """Two half balls and what is between them, along y: corners {x, y, z in 1/4096, nx, ny, nz in 1/16384}, those of the upper colour first; and triangles, clockwise as seen."""
    half = [(math.sin(t), 1.15 + math.cos(t), math.cos(t)) for t in np.linspace(0, math.pi / 2, rings + 1)] + [(1, 0, 0)]; points, tris = [], []
    for s in (1, -1):
        first = len(points); points.append((0, s * half[0][1], 0, 0, s, 0)); at = lambda k, i: first if k == 0 else first + 1 + (k - 1) * around + i % around
        for r, y, n in half[1:]:
            for i in range(around): c, d = math.cos(2 * math.pi * i / around), math.sin(2 * math.pi * i / around); q = math.sqrt(1 - n * n); points.append((r * c, s * y, r * d, q * c, s * n, q * d))
        for i in range(around):
            for k in range(rings + 1):
                a = [at(k, i), at(k, i + 1), at(k + 1, i + 1), at(k + 1, i)]
                if s < 0: a = a[::-1]
                tris += [t for t in ((a[0], a[1], a[2]), (a[0], a[2], a[3])) if len(set(t)) == 3]
    return [tuple(round(v * (4096 if j < 3 else 16384)) for j, v in enumerate(p)) for p in points], tris

def beads():
    """Six balls of 20 triangles in the pill's lower half, which turn with it; the corners of three of them first."""
    g = (1 + 5 ** .5) / 2; ball = np.array([v for a in (-1, 1) for b in (-g, g) for v in ((0, a, b), (a, b, 0), (b, 0, a))]) / math.sqrt(1 + g * g); points, tris = [], []
    faces = [t for t in ((i, j, k) for i in range(12) for j in range(12) for k in range(12)) if t[0] == min(t) and all(np.linalg.norm(ball[a] - ball[b]) < 1.1 for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0]))) and np.dot(np.cross(ball[t[1]] - ball[t[0]], ball[t[2]] - ball[t[0]]), ball[t[0]]) > 0]; assert len(faces) == 20
    for n in range(6):
        t = n * 2.4; at = np.array((.5 * math.cos(t), -.42 - .24 * n, .5 * math.sin(t))) * (1, 1, 1); points += [(*(at + .27 * v), *v) for v in ball]; tris += [tuple(12 * n + i for i in f) for f in faces]
    return [tuple(round(v * (4096 if j < 3 else 16384)) for j, v in enumerate(p)) for p in points], tris

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); art = bytearray(); images = []
    def image(im): images.append((BASE + len(art), (im.height - 1) << 16 | im.width - 1, 4 * im.width)); a = np.asarray(im.convert("RGBA")).astype(np.uint32); art.extend((a[..., 3] << 24 | a[..., 0] << 16 | a[..., 1] << 8 | a[..., 2]).astype("<u4").tobytes())
    for i in range(8): p = gp.frame("survivor", 4, "idle", i); image(p)
    y, x = np.mgrid[0:24, 0:96]; r = np.clip(1 - ((x - 47.5) / 48) ** 2 - ((y - 11.5) / 12) ** 2, 0, 1); s = np.zeros((24, 96, 4), np.uint8); s[..., 3] = 200 * r; image(Image.fromarray(s, "RGBA"))
    stops = (0, (8, 6, 16)), (150, (40, 14, 34)), (185, (96, 30, 36)), (186, (22, 18, 26)), (240, (10, 9, 14)); back = [[int(np.interp(l, [a for a, _ in stops], [c[i] for _, c in stops])) for i in range(3)] for l in range(240)]
    f = open(f"{out}/pill_shapes.h", "w"); f.write("/* Written by sw/pill/pill_data.py */\n"); table = lambda kind, name, v: f.write(f"static const {kind} {name}[] = {{" + ", ".join(map(str, v)) + "};\n")
    for name, (p, t) in ("BIG", pill(16, 4)), ("SMALL", pill(8, 2)), ("BEAD", beads()):
        f.write(f"#define {name}_CORNERS {len(p)}\n#define {name}_TRIANGLES {len(t)}\n"); table("s16", f"{name}_AT", [v for q in p for v in q]); table("u8", f"{name}_TRI", [v for q in t for v in q])
    table("s16", "PILL_SINE", [round(16384 * math.sin(2 * math.pi * i / 1024)) for i in range(1024)]); table("u8", "PILL_SHINE", [round(110 * (i / 64) ** 18) for i in range(65)])
    sun = np.array((-.5, .7, -.55)); sun /= np.linalg.norm(sun); half = sun + (0, 0, -1); half /= np.linalg.norm(half); table("s16", "PILL_SUN", np.rint(sun * 16384).astype(int)); table("s16", "PILL_HALF", np.rint(half * 16384).astype(int))
    table("u32", "PILL_BACK", [f"0x{r << 16 | g << 8 | b:06X}" for r, g, b in back])
    f = open(f"{out}/pill_data.h", "w"); f.write("/* Written by sw/pill/pill_data.py */\n"); table("u32", "IMAGE", [f"0x{v:X}" for q in images for v in q]); f.write(f"#define FOOT {gp.FOOT['survivor']}\n"); open(f"{out}/art.bin", "wb").write(art)

if __name__ == "__main__": main()
