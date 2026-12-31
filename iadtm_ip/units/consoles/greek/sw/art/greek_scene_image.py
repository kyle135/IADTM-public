#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The scene of greek_scene.py as Greek's DDR holds it, for sw/greek_scene.c.

    greek_scene_image.py <out directory> [<first picture>:<pictures> ...]

writes scene.bin, which goes to H'4000000 as 32-bit little-endian words:

    0  "GRK1"       1  pictures     2  the picture to begin with
    3  address of the images: 4 words each, the sprite engine's TEX_ADR, TEX_SIZE, 0 and TEX_ROW
    4  address of the index: the address of each picture
    5  address of the palette       6  its colours, as PAL_DAT takes them
    7  lines: 240, each shown twice, or 480       8  the steps A and D of what doesn't zoom: 9 has D

A picture is a word {the TINT of all its sprites in 31:8, 80h a channel leaves them as they are, sprites in 7:0}, the
zoom's two steps, A and D (half a texel for a dot and one for a line at size 1), B, which slants it, and four or five words a sprite, the front one first:
{19 1 if three words more follow, its own A, D and B; 18 1 if U0 and V0 are both below 1 and share a word, V0 in 31:16; 17 1 for what doesn't zoom, 16 1 for added light, 15:0 image} and the engine's XY, BOX, U0 and V0.

For each <first>:<pictures> it also writes want_<first>.rgb, 640 dots x those lines of 3 bytes a picture: what
the engine should show, worked out here from its specification (sections 6 and 7) for greek_scene_tb.
"""
import os, struct, sys
import numpy as np
import greek_scene as gs
if os.environ.get("LEVEL"): __import__(os.environ["LEVEL"])       # Another level: it tells greek_scene what to play

BASE, W, H = 0x04000000, 640, 240 * gs.K
LINE = 6400 // gs.K                             # Clocks that the engine has for a line
LIMIT = LINE - 200                              # What a line may take here, by the rough count below
LESS = ["puff", "alarm", "blast", "beacon", "lamp", "find", "under", "shade", "splat", "scorch"]      # What goes first if it is more

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    pics = gs.run(); ims = gs.A.ims + ([gs.ground().convert("RGBA")] if gs.GROUND else []); bg = len(ims) - 1
    colors = {(0, 0, 0, 0): 0}; index = []
    for im in ims:
        a = np.asarray(im).astype(int); alpha = (a[..., 3] * 16 + 127) // 255; key = np.where(alpha > 0, a[..., 0] << 24 | a[..., 1] << 16 | a[..., 2] << 8 | alpha, 0)
        u, inv = np.unique(key, return_inverse=True)
        for k in u.tolist():
            if k: colors.setdefault((k >> 24, k >> 16 & 255, k >> 8 & 255, k & 255), len(colors))
        index.append(np.array([colors[(k >> 24, k >> 16 & 255, k >> 8 & 255, k & 255)] if k else 0 for k in u.tolist()])[inv].reshape(key.shape))
    assert len(colors) <= 256, "more colours than a palette of 8 bits has"
    pal = np.array(list(colors)); size = lambda i: ims[i].size; shown = []; worst = (0, 0, 0); over = bad = 0; gone = {}; kind = {i: k[0] if isinstance(k, tuple) else k for k, i in gs.A.ids.items()}
    for n, pic in enumerate(pics):
        placed, steps = gs.place(pic, size); placed = [(bg if q[0] < 0 else q[0], *q[1:]) for q in reversed(placed)]; shown.append((np.array([min(255, round(pic[2] * 8 * q)) for q in (pic[5][:3] if len(pic) > 5 else (1, 1, 1))]), placed, steps))
        def cost(q): return 12 + max(q[3], 4 * ((q[3] * steps[q[8]][0] >> 21) + 2))
        clocks = np.zeros(H, int)                                                             # About: a clock a dot, or the time to read its texels, and 12 a sprite
        for q in placed: clocks[q[2]:q[2] + q[4]] += cost(q)
        while clocks.max() > LIMIT:                                                           # Too much: what is missed least goes, on the busiest line
            at = int(clocks.argmax()); left = [(LESS.index(kind[q[0]]), -q[3], k) for k, q in enumerate(placed) if kind.get(q[0]) in LESS and q[2] <= at < q[2] + q[4]]
            if not left: break
            q = placed.pop(min(left)[2]); clocks[q[2]:q[2] + q[4]] -= cost(q); gone[kind[q[0]]] = gone.get(kind[q[0]], 0) + 1
        worst = max(worst, (int(clocks.max()), n, int(clocks.argmax()))); over += int((clocks > LINE).sum()); bad += clocks.max() > LINE
    most = max(len(s) for _, s, _ in shown); assert most <= 200, "more sprites than sw/greek_scene.c takes"

    data = bytearray(64)
    def put(b, on=8): data.extend(bytes(-len(data) % on)); a = len(data); data.extend(b); return BASE + a        # Textures begin on 8 bytes
    def words(w): return struct.pack(f"<{len(w)}I", *[v & 0xFFFFFFFF for v in w])
    def sprite(i, x, y, w, h, u0, v0, add, step, steps):
        few = 0 <= u0 < 65536 and 0 <= v0 < 65536; own = step > 1; a, d, b = steps[step]
        return own << 19 | few << 18 | (step == 1) << 17 | add << 16 | i, y << 16 | x, (h - 1) << 16 | w - 1, *((v0 << 16 | u0,) if few else (u0, v0)), *((a, d, b) if own else ())
    table = []
    kept = {}                                                                                 # Each only once
    for ix in index:
        h, w = ix.shape; row = (w + 7) // 8 * 8; t = np.zeros((h, row), np.uint8); t[:, :w] = ix
        assert w <= 1024 and h <= 1024, "larger than the engine's textures"
        if (t == t[0]).all(): t, row = t[:1], 0                                               # All lines the same, as in a shadow over a room: one is enough
        t = t.tobytes(); at_ = kept[t] if t in kept else kept.setdefault(t, put(t)); table += [at_, (h - 1) << 16 | w - 1, 0, row]
    at = [put(on=4, b=words([int(light[0]) << 24 | int(light[1]) << 16 | int(light[2]) << 8 | len(s), *steps[0]] + [v for i, x, y, w, h, u0, v0, add, fixed in s for v in sprite(i, x, y, w, h, u0, v0, add, fixed, steps)])) for light, s, steps in shown]
    head = [0x47524B31, len(pics), 0, put(words(table)), put(words(at)), put(words([int(a) << 24 | int(r) << 16 | int(g) << 8 | int(b) for r, g, b, a in pal])), len(pal)]
    head += [H, *shown[0][2][1][:2]]; data[:40] = words(head); assert len(data) <= 32 << 20, f"{len(data)} bytes are more than Greek's 32 MB of DDR"; open(f"{out}/scene.bin", "wb").write(data)
    print(f"scene.bin: {len(data)} bytes, {len(pics)} pictures, {len(ims)} images, {len(pal)} colours, at most {most} sprites, busiest line about {worst[0]} clocks of {LINE} (picture {worst[1]}, line {worst[2]}); {over} lines in {bad} pictures have too many; left out: {gone}")

    def want(light, s, steps):
        c = np.zeros((H, W, 3), np.int64); k = np.zeros((H, W, 1), np.int64)            # Colour, and how much is covered
        for q in s:
            i, x, y, w, h, _, _, add, _ = q; u, v, on = gs.texels(q, steps, size); x0, x1, y0, y1 = x, x + w, y, y + h
            e = pal[np.where(on, index[i][v, u], 0)]; a = e[..., 3:] * 16; q = np.minimum(255 * a, (e[..., :3] * a * light + 64) >> 7)
            C, K = c[y0:y1, x0:x1], k[y0:y1, x0:x1]; t = 256 - K
            C[:] = np.minimum(255, C + ((q * 16 * t + 524288) >> 20))
            if not add: K[:] = K + ((a * 16 * t + 2048) >> 12)
        return c.astype(np.uint8)
    for arg in sys.argv[2:]:
        first, n = map(int, arg.split(":"))
        with open(f"{out}/want_{first}.rgb", "wb") as f:
            for j in range(n): f.write(want(*shown[(first + j) % len(shown)]).tobytes())

if __name__ == "__main__": main()
