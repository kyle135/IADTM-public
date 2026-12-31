#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What sw/corridor/corridor.c needs: corridor_data.py <out directory> writes corridor_data.h, tables, and art.bin for the DDR: textures of 8 bits a texel, then the staff.

Posters, warnings and people are Charon's (sw/charon/art)."""
import math, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../charon/art")); os.environ.update(LEVEL="charon_hospital", HI="2")
import numpy as np
from PIL import Image
import charon_people as gp, charon_hospital as gh
BASE = 0x04040000
ink = lambda m, i=1: tuple(int(v) for v in gh.ink(m, i))
twice = lambda a: a.repeat(2, 0).repeat(2, 1)

def textures():
    """Floor, ceiling, wall, door, six walls with something to read on them, a sign for the ceiling."""
    g = np.random.default_rng(4); floor = np.zeros((128, 128, 3), np.uint8); floor[:] = (88, 102, 106)
    for y in range(0, 128, 32):
        for x in range(0, 128, 32): floor[y + 1:y + 32, x + 1:x + 32] = (96, 112, 116) if (x + y) // 32 % 2 else (74, 88, 94)
    for _ in range(9): x, y = g.integers(4, 110, 2); r = int(g.integers(3, 8)); Y, X = np.mgrid[:128, :128]; floor[((X - x) / 1.6) ** 2 + (Y - y) ** 2 < r * r] = (92, 40, 38)
    for _ in range(160): x, y = g.integers(0, 127, 2); floor[y, x:x + 2] = (60, 72, 78)
    top = np.zeros((64, 64, 3), np.uint8); top[:] = (64, 72, 74); top[0] = top[:, 0] = top[32] = top[:, 32] = (44, 50, 54); top[6:27, 8:57] = (150, 158, 150); top[8:25, 10:55] = (236, 240, 214); top[16, 10:55] = (190, 200, 184)
    wall = np.zeros((128, 128, 3), np.uint8); wall[:] = (150, 164, 156); wall[:6] = (90, 104, 104); wall[62:] = (56, 116, 112); wall[60:66] = (206, 214, 200); wall[120:] = (34, 50, 54); wall[66:120, ::32] = (44, 98, 96); wall[6:60, 0] = (132, 146, 140)
    for x, y, n in ((20, 90, 9), (76, 100, 7), (100, 70, 8)): wall[y:y + n, x] = (40, 88, 88)
    door = wall.copy(); door[10:120, 22:106] = (50, 62, 68); door[14:120, 27:101] = (104, 130, 132); door[14:120, 63:65] = (50, 62, 68); door[108:120, 27:101] = (130, 140, 140)
    for x in (34, 72): door[26:58, x:x + 22] = (50, 62, 68); door[28:56, x + 2:x + 20] = (24, 34, 44); door[30:40, x + 4:x + 8] = (70, 96, 108)
    door[74:78, 30:60] = door[74:78, 68:98] = (170, 186, 184); out = [floor, top, wall, door]
    for n in ("lethe", "lyssa", "bitten", "ker", "wash", "ara"):
        p = np.asarray(gh.poster(n))[..., :3]; w = wall.copy(); p = p[:, :126]; x = (128 - p.shape[1]) // 2; w[13:15 + 44, x + 1:x + 1 + p.shape[1]] = (96, 108, 104); w[11:55, x:x + p.shape[1]] = p; out.append(w)
    sign = np.zeros((64, 256, 3), np.uint8); p = np.asarray(gh.poster("stop"))[..., :3]; sign[10:54, 58:198] = p; return out, sign

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True); art, pal, tex, images = bytearray(), [(0, 0, 0)], [], []; lots, sign = textures()
    for i, a in enumerate((*lots, sign)):                       # Colour 0 is a hole, so what is black in the sign isn't there
        h, w = a.shape[:2]; u, inv = np.unique(a.reshape(-1, 3), axis=0, return_inverse=True)
        place = [0 if i == len(lots) and c == (0, 0, 0) else pal.index(c) if c in pal[1:] else pal.append(c) or len(pal) - 1 for c in map(tuple, u.tolist())]
        tex.append((BASE + len(art), w.bit_length() - 1, h.bit_length() - 1)); art += np.array(place, np.uint8)[inv.reshape(-1)].tobytes()
    assert len(pal) <= 256; feet = []
    for who in ("nurse", "nurse2", "doctor", "nurse3"):
        for turn in (4, 0):                                     # Towards us, and away
            f = [np.asarray(gp.frame(who, turn, "run", i).convert("RGBA")) for i in range(12)]; seen = np.any([q[..., 3] > 0 for q in f], 0); y, x = np.where(seen); x0, x1, y0, y1 = x.min(), x.max() + 1, y.min(), y.max() + 1; x1 += (x1 - x0) % 2
            feet += [88 - x0, 2 * gp.FOOT[who] - y0]
            for q in f: a = q[y0:y1, x0:x1].astype(np.uint32); images.append((BASE + len(art), (y1 - y0 - 1) << 16 | x1 - x0 - 1, 4 * (x1 - x0))); art += (a[..., 3] << 24 | a[..., 0] << 16 | a[..., 1] << 8 | a[..., 2]).astype("<u4").tobytes()
    f = open(f"{out}/corridor_data.h", "w"); f.write("/* Written by sw/corridor/corridor_data.py */\n"); table = lambda kind, name, v: f.write(f"static const {kind} {name}[] = {{" + ", ".join(map(str, v)) + "};\n")
    table("s16", "SINE", [round(16384 * math.sin(2 * math.pi * i / 1024)) for i in range(1024)]); table("u32", "PALETTE", [f"0x{r << 16 | g << 8 | b:06X}" for r, g, b in pal]); f.write(f"#define COLORS {len(pal)}\n#define TEXTURES {len(tex)}\n")
    table("u32", "TEXTURE", [f"TE_TEXTURE(0x{a:X}, {w}, {h})" for a, w, h in tex]); table("u32", "IMAGE", [f"0x{v:X}" for q in images for v in q]); table("u8", "FEET", feet); open(f"{out}/art.bin", "wb").write(art)
    print(f"{len(pal)} colours, {len(art)} bytes of art"); assert len(art) < 0x3C0000

if __name__ == "__main__": main()
