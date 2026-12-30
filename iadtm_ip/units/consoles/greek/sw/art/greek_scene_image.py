#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The scene of greek_scene.py as Greek's DDR holds it, for sw/greek_scene.c.

    greek_scene_image.py <out directory> [<first picture>:<pictures> ...]

writes scene.bin, which goes to H'4000000 as 32-bit little-endian words:

    0  "GRK1"       1  pictures     2  the picture to begin with
    3  address of the images: 4 words each, the sprite engine's TEX_ADR, TEX_SIZE, 0 and TEX_ROW
    4  address of the index: the address of each picture
    5  address of the palette       6  its colours, as PAL_DAT takes them

A picture is a word {light, a TINT for each channel, in 31:16, sprites in 15:0}, the zoom's two steps, A and D (half
a texel for a dot and one for a line at size 1), and five words a sprite, the front one first:
{17 1 for what doesn't zoom, 16 1 for added light, 15:0 image} and the engine's XY, BOX, U0 and V0.

For each <first>:<pictures> it also writes want_<first>.rgb, 640 x 240 dots of 3 bytes a picture: what
the engine should show, worked out here from its specification (sections 6 and 7) for greek_scene_tb.
"""
import os, struct, sys
import numpy as np
import greek_scene as gs

BASE, W, H = 0x04000000, 640, 240

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    pics, ground = gs.run(), gs.ground().convert("RGBA"); ims = gs.A.ims + [ground]; bg = len(ims) - 1
    colors = {(0, 0, 0, 0): 0}; index = []
    for im in ims:
        a = np.asarray(im).astype(int); alpha = (a[..., 3] * 16 + 127) // 255; key = np.where(alpha > 0, a[..., 0] << 24 | a[..., 1] << 16 | a[..., 2] << 8 | alpha, 0)
        u, inv = np.unique(key, return_inverse=True)
        for k in u.tolist():
            if k: colors.setdefault((k >> 24, k >> 16 & 255, k >> 8 & 255, k & 255), len(colors))
        index.append(np.array([colors[(k >> 24, k >> 16 & 255, k >> 8 & 255, k & 255)] if k else 0 for k in u.tolist()])[inv].reshape(key.shape))
    assert len(colors) <= 256, "more colours than a palette of 8 bits has"
    pal = np.array(list(colors)); size = lambda i: ims[i].size; shown = []; worst = (0, 0, 0)
    for n, pic in enumerate(pics):
        placed, steps = gs.place(pic, size); placed = [(bg if q[0] < 0 else q[0], *q[1:]) for q in reversed(placed)]; shown.append((pic[2] * 8, placed, steps))
        clocks = np.zeros(H, int)                                                             # About: a clock a dot, or the time to read its texels, and 12 a sprite
        for i, x, y, w, h, _, _, _, fixed in placed: clocks[y:y + h] += 12 + max(w, 4 * ((w * steps[fixed][0] >> 21) + 2))
        worst = max(worst, (int(clocks.max()), n, int(clocks.argmax())))
    most = max(len(s) for _, s, _ in shown); assert most <= 200, "more sprites than sw/greek_scene.c takes"

    data = bytearray(64)
    def put(b): a = len(data); data.extend(b); data.extend(bytes(-len(data) % 32)); return BASE + a
    def words(w): return struct.pack(f"<{len(w)}I", *[v & 0xFFFFFFFF for v in w])
    table = []
    for ix in index:
        h, w = ix.shape; row = (w + 7) // 8 * 8; t = np.zeros((h, row), np.uint8); t[:, :w] = ix
        table += [put(t.tobytes()), (h - 1) << 16 | w - 1, 0, row]
    at = [put(words([light << 16 | len(s), *steps[0]] + [v for i, x, y, w, h, u0, v0, add, fixed in s for v in (fixed << 17 | add << 16 | i, y << 16 | x, (h - 1) << 16 | w - 1, u0, v0)])) for light, s, steps in shown]
    head = [0x47524B31, len(pics), 0, put(words(table)), put(words(at)), put(words([int(a) << 24 | int(r) << 16 | int(g) << 8 | int(b) for r, g, b, a in pal])), len(pal)]
    data[:28] = words(head); open(f"{out}/scene.bin", "wb").write(data)
    print(f"scene.bin: {len(data)} bytes, {len(pics)} pictures, {len(ims)} images, {len(pal)} colours, at most {most} sprites, busiest line about {worst[0]} clocks (picture {worst[1]}, line {worst[2]})")

    def want(light, s, steps):
        c = np.zeros((H, W, 3), np.int64); k = np.zeros((H, W, 1), np.int64)            # Colour, and how much is covered
        for q in s:
            i, x, y, w, h, _, _, add, _ = q; u, v, on = gs.texels(q, steps, size); x0, x1, y0, y1 = x, x + w, y, y + h
            e = pal[np.where(on, index[i][v[:, None], u], 0)]; a = e[..., 3:] * 16; q = np.minimum(255 * a, (e[..., :3] * a * light + 64) >> 7)
            C, K = c[y0:y1, x0:x1], k[y0:y1, x0:x1]; t = 256 - K
            C[:] = np.minimum(255, C + ((q * 16 * t + 524288) >> 20))
            if not add: K[:] = K + ((a * 16 * t + 2048) >> 12)
        return c.astype(np.uint8)
    for arg in sys.argv[2:]:
        first, n = map(int, arg.split(":"))
        with open(f"{out}/want_{first}.rgb", "wb") as f:
            for j in range(n): f.write(want(*shown[(first + j) % len(shown)]).tobytes())

if __name__ == "__main__": main()
