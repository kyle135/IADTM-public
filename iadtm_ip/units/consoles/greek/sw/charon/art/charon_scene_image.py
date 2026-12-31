#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The scene of charon_scene.py as Greek's DDR holds it, for sw/greek_scene.c.

    charon_scene_image.py <out directory> [<first picture>:<pictures> ...]

writes scene.bin, which goes to H'4000000 as 32-bit little-endian words:

    0  "GRK3"       1  pictures     2  the picture to begin with
    3  address of the images: 4 words each, the sprite engine's TEX_ADR and TEX_SIZE, 1 if it is shown mirrored, and TEX_ROW
    4  address of the index: the address of each picture
    5  address of the palette       6  its colours, as PAL_DAT takes them
    7  lines: 240, each shown twice, or 480
    8  the view of what doesn't move with the picture: 8 words, as below
    16  address of the sound: charon_sound.py

A picture is a word {the TINT of all its sprites in 31:8, 80h a channel leaves them as they are, sprites in 7:0}, its view,
and its sprites, the front one first. A view is A, D and B, the engine's steps, then M and N, the dots and lines that a texel
takes, X0 and Y0, where the world's corner is on the screen, and LEAN, how many dots a line is further left than the one above it. All have 16
bits after the point. The SH-2 works out from them where a sprite is, and what the screen's edge leaves of it: see project().

A sprite is {17 1 for what doesn't move, 16 1 for added light, 15:0 image} and {Y, X}, its corner in the world in texels. With
bit 19 it has a size of its own, and all is there: XY, BOX, U0, V0, A, D and B as the engine takes them.
Where some sprites in a row were there before, in an earlier picture, there is one word instead: {31 1, 30:24 how many
less 1, 23:0 where, in words from the scene's beginning}. What is there are always sprites, never such a word.

For each <first>:<pictures> it also writes want_<first>.rgb, 640 dots x those lines of 3 bytes a picture: what
the engine should show, worked out here from its specification (sections 6 and 7) for greek_scene_tb.
"""
import math, os, struct, sys
import numpy as np
import charon_scene as gs, charon_sound
if os.environ.get("LEVEL"): __import__(os.environ["LEVEL"])       # Another level: it tells charon_scene what to play

BASE, W, H = 0x04000000, 640, 240 * gs.K
LINE = 6400 // gs.K                             # Clocks that the engine has for a line
LIMIT = LINE - 200                              # What a line may take here, by the rough count below
LESS = ["puff", "alarm", "blast", "beacon", "lamp", "find", "under", "shade", "splat", "scorch", "firelight", "cityfire"]      # What goes first if it is more
SMALL = ["puff", "bit", "wood", "rag", "spark", *LESS[1:]]                      # The same where there are too many sprites

def views(pic):
    """The view of a picture, and that of what doesn't move with it."""
    sx, sy, _, _, (z, cx, cy) = pic[:5]; qx, qy, lean = pic[5][3:] if len(pic) > 5 else (1, 1, 0); one = 65536; wide, tall = 2, gs.K; a, m, n = round(one * gs.K / wide / z / qx), round(one * wide * z * qx / gs.K), round(one * tall * z * qy / gs.K)
    yield a, round(one * gs.K / tall / z / qy), -round(a * lean), m, n, (W * one >> 1) - round((cx - sx) * gs.K * m), (H * one >> 1) - round((cy - sy) * gs.K * n), round(one * lean)
    yield round(one * gs.K / wide), round(one * gs.K / tall), 0, round(one * wide / gs.K), round(one * tall / gs.K), 0, 0, 0
def project(X, Y, w, h, view):
    """As project() in sw/greek_scene.c, to the bit: x, y, width, height, u0 and v0 of what is on the screen, or None."""
    a, d, _, m, n, x0, y0, lean = view; l = X * m + x0; t = Y * n + y0; r, b = l + w * m, t + h * n
    y, y1 = max(0, t + 32767 >> 16), min(H, b + 32767 >> 16)
    if y >= y1: return None
    s = lean * (2 * y + 1 - H) >> 1; e = lean * (2 * y1 - 1 - H) >> 1
    x, x1 = max(0, l + min(s, e) + 32767 >> 16), min(W, r + max(s, e) + 32767 >> 16)
    return (x, y, x1 - x, y1 - y, ((x << 16) + 32768 - s - l) * a >> 16, ((y << 16) + 32768 - t) * d >> 16) if x < x1 else None

def fewer(keys, most=255):
    """Colours that become others until there are no more than most: again and again the one that is the least loss, by how
    far it is from its nearest and how many dots have it. keys: {red, green, blue, opacity as one number: dots}."""
    k = np.array(sorted(keys), np.int64); n = np.array([keys[int(v)] for v in k], float); c = np.stack([k >> 24, k >> 16 & 255, k >> 8 & 255, (k & 255) * 24], 1).astype(float); to = np.arange(len(k)); live = np.ones(len(k), bool)
    d = ((c[:, None] - c[None]) ** 2 * (2, 4, 3, 3)).sum(2); np.fill_diagonal(d, np.inf); far = 0
    for _ in range(len(k) - most):
        near = np.where(live[None], d, np.inf); j = near.argmin(1); cost = np.where(live, near[np.arange(len(k)), j] * np.sqrt(n), np.inf); i = int(cost.argmin()); far = max(far, near[i, j[i]]); to[to == i] = j[i]; n[j[i]] += n[i]; live[i] = False
    if len(k) > most: print(f"{len(k)} colours are {most}: the furthest moved by {math.sqrt(far / 9):.1f} of 255")
    return {int(a): int(k[b]) for a, b in zip(k, to)}

def main():
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    pics = gs.run(); ims = gs.A.ims + ([gs.ground().convert("RGBA")] if gs.GROUND else []); bg = len(ims) - 1
    colors = {(0, 0, 0, 0): 0}; index = []; found = []; dots = {}; used = {q[0] for pic in pics for q in pic[3]}
    for i, im in enumerate(ims):
        a = np.asarray(im).astype(int); alpha = (a[..., 3] * 16 + 127) // 255; key = np.where(alpha > 0, a[..., 0] << 24 | a[..., 1] << 16 | a[..., 2] << 8 | alpha, 0)
        if i not in used and i != bg: key[:] = 0                                             # Made and never shown
        u, inv, n = np.unique(key, return_inverse=True, return_counts=True); found.append((u.tolist(), inv, key.shape))
        for k, m in zip(u.tolist(), n.tolist()):
            if k: dots[k] = dots.get(k, 0) + m
    now = fewer(dots)
    for u, inv, shape in found:
        for k in u:
            if k: k = now[k]; colors.setdefault((k >> 24, k >> 16 & 255, k >> 8 & 255, k & 255), len(colors))
        index.append(np.array([colors[(now[k] >> 24, now[k] >> 16 & 255, now[k] >> 8 & 255, now[k] & 255)] if k else 0 for k in u])[inv].reshape(shape))
    assert len(colors) <= 256, "more colours than a palette of 8 bits has"
    pal = np.array(list(colors)); size = lambda i: ims[i].size; shown = []; worst = (0, 0, 0); over = bad = 0; gone = {}; kind = {i: k[0] if isinstance(k, tuple) else k for k, i in gs.A.ids.items()}
    whole = {i for i, im in enumerate(ims) if im.getchannel("A").getextrema()[0] == 255}      # Nothing shows through these
    for n, pic in enumerate(pics):
        steps = [*views(pic)]; placed = []
        for i, x, y, add, fixed, *g in ([(-1, -16, -16, 0, 0)] if gs.GROUND else []) + pic[3]:
            if g:                                                                             # A size of its own
                q, st = gs.place((*pic[:3], [(i, x, y, add, fixed, *g)], *pic[4:]), size); q and (steps.append(st[-1]), placed.append((*q[0][:8], len(steps) - 1, 0, 0)))
                continue
            ox, oy = gs.A.off[i] if i >= 0 else (0, 0); X, Y = round(x * gs.K) + ox, round(y * gs.K) + oy; q = project(X, Y, *size(i), steps[fixed])
            if q: placed.append((bg if i < 0 else i, *q, add, fixed, X, Y))
        placed.reverse(); shown.append((np.array([min(255, round(pic[2] * 8 * q)) for q in (pic[5][:3] if len(pic) > 5 else (1, 1, 1))]), placed, steps))
        def cost(q): return 12 + max(q[3], 4 * ((q[3] * steps[q[8]][0] >> 21) + 2))
        clocks = np.zeros(H, int)                                                             # About: a clock a dot, or the time to read its texels, and 12 a sprite
        for q in placed: clocks[q[2]:q[2] + q[4]] += cost(q)
        if clocks.max() > LIMIT and not steps[0][7]:                                          # First the floor's lines that are all behind walls and doors: nobody misses those
            hid = np.zeros((H, W), bool); clocks[:] = 0; cut = []
            for q in placed:
                if q[0] in whole and not q[7] and kind.get(q[0]) != "floor": hid[q[2]:q[2] + q[4], q[1]:q[1] + q[3]] = True
            for q in placed:
                if kind.get(q[0]) != "floor" or q[8]: cut.append(q); continue
                see = np.flatnonzero(np.diff(np.r_[False, ~hid[q[2]:q[2] + q[4], q[1]:q[1] + q[3]].all(1), False])).tolist()
                if see == [0, q[4]]: cut.append(q); continue
                a, d, b, _, n_, _, y0, _ = steps[0]; steps.append((a, d, b)); cut += [(*q[:2], q[2] + r, q[3], e - r, q[5], ((q[2] + r << 16) + 32768 - q[10] * n_ - y0) * d >> 16, 0, len(steps) - 1, 0, 0) for r, e in zip(see[::2], see[1::2])]
            placed[:] = cut
            for q in placed: clocks[q[2]:q[2] + q[4]] += cost(q)
        while clocks.max() > LIMIT:                                                           # Too much: what is missed least goes, on the busiest line
            at = int(clocks.argmax()); left = [(LESS.index(kind[q[0]]), -q[3], k) for k, q in enumerate(placed) if kind.get(q[0]) in LESS and q[2] <= at < q[2] + q[4]]
            if not left: break
            q = placed.pop(min(left)[2]); clocks[q[2]:q[2] + q[4]] -= cost(q); gone[kind[q[0]]] = gone.get(kind[q[0]], 0) + 1
        while len(placed) > 200:                                                              # And no more than the player takes
            q = placed.pop(min((SMALL.index(kind[q[0]]), k) for k, q in enumerate(placed) if kind.get(q[0]) in SMALL)[1]); clocks[q[2]:q[2] + q[4]] -= cost(q); gone[kind[q[0]]] = gone.get(kind[q[0]], 0) + 1
        worst = max(worst, (int(clocks.max()), n, int(clocks.argmax()))); over += int((clocks > LINE).sum()); bad += clocks.max() > LINE
    most = max(len(s) for _, s, _ in shown); assert most <= 200, "more sprites than sw/greek_scene.c takes"

    data = bytearray(96)
    def put(b, on=8): data.extend(bytes(-len(data) % on)); a = len(data); data.extend(b); return BASE + a        # Textures begin on 8 bytes
    def words(w): return struct.pack(f"<{len(w)}I", *[v & 0xFFFFFFFF for v in w])
    def sprite(i, x, y, w, h, u0, v0, add, step, X, Y, steps):
        if step < 2: return step << 17 | add << 16 | i, (Y & 0xFFFF) << 16 | X & 0xFFFF
        a, d, b = steps[step]
        if flip[i]: u0, a, b = (size(i)[0] << 16) - 1 - u0, -a, -b
        return 1 << 19 | add << 16 | i, y << 16 | x, (h - 1) << 16 | w - 1, u0, v0, a, d, b
    table = []; flip = []
    kept = {}                                                                                 # Each only once
    for ix in index:
        h, w = ix.shape; row = (w + 7) // 8 * 8; t = np.zeros((h, row), np.uint8); t[:, :w] = ix
        assert w <= 1024 and h <= 1024, "larger than the engine's textures"
        if (t == t[0]).all(): t, row = t[:1], 0                                               # All lines the same, as in a shadow over a room: one is enough
        m = np.zeros_like(t); m[:, :w] = t[:, :w][:, ::-1]; t, m = t.tobytes(), m.tobytes(); flip.append(t not in kept and m in kept)      # The engine turns it round
        at_ = kept[m] if flip[-1] else kept[t] if t in kept else kept.setdefault(t, put(t)); table += [at_, (h - 1) << 16 | w - 1, int(flip[-1]), row]
    at = []; row = []; where = {}                                                             # Every sprite written so far and its place, and the last place of each two in a row
    for light, s, steps in shown:
        s = [sprite(*q, steps) for q in s]; out_ = [int(light[0]) << 24 | int(light[1]) << 16 | int(light[2]) << 8 | len(s), *steps[0]]; data.extend(bytes(-len(data) % 4)); base = len(data) // 4; i = 0; new = []
        while i < len(s):
            j = where.get((s[i], s[i + 1]), -1) if i + 1 < len(s) else -1; n = 0
            while j >= 0 and n < 128 and i + n < len(s) and j + n < len(row) and row[j + n][0] == s[i + n] and (n == 0 or row[j + n][1] == row[j + n - 1][1] + len(s[i + n - 1])): n += 1
            if n > 1: out_.append(1 << 31 | n - 1 << 24 | row[j][1]); i += n; continue
            new.append((s[i], base + len(out_))); out_ += s[i]; i += 1
        for q in new:
            if row and q[1] == row[-1][1] + len(row[-1][0]): where[row[-1][0], q[0]] = len(row) - 1
            row.append(q)
        at.append(put(words(out_), 4))
    head = [0x47524B33, len(pics), 0, put(words(table)), put(words(at)), put(words([int(a) << 24 | int(r) << 16 | int(g) << 8 | int(b) for r, g, b, a in pal])), len(pal)]
    head += [H, *shown[0][2][1]]; head += [charon_sound.image(put, words, gs.MOODS, gs.SOUNDS)]; data[:4 * len(head)] = words(head); print(len(data), "bytes"); assert len(data) <= 64 << 20, f"{len(data)} bytes are more than Greek's 64 MB of DDR"; open(f"{out}/scene.bin", "wb").write(data)
    print(f"scene.bin: {len(data)} bytes, {len(pics)} pictures, {len(ims)} images, {len(pal)} colours, at most {most} sprites, busiest line about {worst[0]} clocks of {LINE} (picture {worst[1]}, line {worst[2]}); {over} lines in {bad} pictures have too many; left out: {gone}")

    def want(light, s, steps):
        c = np.zeros((H, W, 3), np.int64); k = np.zeros((H, W, 1), np.int64)            # Colour, and how much is covered
        for q in s:
            i, x, y, w, h, _, _, add = q[:8]; u, v, on = gs.texels(q[:9], [st[:3] for st in steps], size); x0, x1, y0, y1 = x, x + w, y, y + h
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
