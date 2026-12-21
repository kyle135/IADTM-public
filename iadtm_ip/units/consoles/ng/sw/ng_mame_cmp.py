#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare ng's frames with MAME's (Gate 9).

ng's frames are the PPM files ng_cart_tb writes (<dir>/frame_<n>.ppm). ng_vout makes each
8-bit channel from six bits {X4-X1, X0, !dark} with its top two bits repeated, so a
pixel's palette word comes back exactly from its colour. MAME's frames are raw ARGB
dumps (<dir>/fNNNNN_320x224_*.raw, from sw/ng_mame_dump.lua). MAME 0.242 colours a
palette word through the board's resistor network (src/mame/video/neogeo.cpp,
create_rgb_lookups, with compute_resistor_weights from src/emu/video/resnet.cpp), which
mame_lookup() repeats here; ng's frame, so converted, must equal MAME's byte for byte.

Both number frames from reset, each ending at the vertical blank, and ng's frame n is
compared with MAME's frame n. A frame in which either machine wrote VRAM while drawing
it (<ng dir>/frame_writes.txt, <mame dir>/writes.txt) depends on where in the picture
each write fell, which the two need not agree on (their 68000 timing and the raster's
place at reset differ), so such a frame may differ; every other frame must be equal,
and at least half of ng's frames must be equal. Exit status 0 when that holds.

MAME also draws each line at its end from what is in VRAM then, where the hardware (and ng)
reads a line's sprites up to 2 lines before. So ng_cart_tb writes each frame a second time,
drawn from ng's VRAM in MAME's way (<ng dir>/frame_mame_<n>.ppm), and a frame written while
drawn is also equal if that picture is: both machines then made the same writes on the same
lines, and only the drawing differs. Such frames are counted apart.

usage: ng_mame_cmp.py <ng frame dir> <mame frame dir>
"""
import argparse
import glob
import os
import re
import sys

W, H = 320, 224
RES = [3900, 2200, 1000, 470, 220]


def resistor_weights(pulldown, scaler):
    """MAME's compute_resistor_weights for one network of five resistors to 0-255."""
    w = []
    for n in range(5):
        r0 = 1.0 / 1e12 if pulldown == 0 else 1.0 / pulldown
        r1 = 1.0 / 1e12
        for j in range(5):
            if j == n:
                r1 += 1.0 / RES[j]
            else:
                r0 += 1.0 / RES[j]
        r0 = 1.0 / r0
        r1 = 1.0 / r1
        vout = 255.0 * r0 / (r1 + r0)
        w.append(min(max(vout, 0.0), 255.0))
    scale = 255.0 / sum(w) if scaler < 0 else scaler
    return [x * scale for x in w], scale


def mame_lookup():
    """lookup[level][dark] for the normal (unshadowed) palette."""
    normal, scaler = resistor_weights(0, -1.0)
    dark, _ = resistor_weights(8200, scaler)
    table = []
    for i in range(32):
        bits = [(i >> k) & 1 for k in range(5)]          # i0 (3900 ohm) first
        table.append([int(sum(wt * b for wt, b in zip(ws, bits)) + 0.5) for ws in (normal, dark)])
    return table


def read_ppm(path):
    with open(path) as f:
        tok = f.read().split()
    assert tok[0] == 'P3' and tok[1:4] == [str(W), str(H), '255'], path
    v = list(map(int, tok[4:]))
    return [tuple(v[i:i + 3]) for i in range(0, len(v), 3)]


def ng_to_mame(pixels, lut):
    """ng RGB -> palette word fields -> MAME RGB; None where ng's colour is not one of
    its own (a channel whose low two bits do not repeat its top two)."""
    out = []
    for px in pixels:
        six = []
        for c in px:
            s = c >> 2
            if (c & 3) != (s >> 4):
                return None
            six.append(s)
        darks = {1 - (s & 1) for s in six}
        if len(darks) != 1:
            return None
        d = darks.pop()
        out.append(tuple(lut[s >> 1][d] for s in six))
    return out


def read_raw(path):
    b = open(path, 'rb').read()
    assert len(b) == W * H * 4, path
    # ARGB32 little-endian words: B, G, R, A in memory
    return [(b[i + 2], b[i + 1], b[i]) for i in range(0, len(b), 4)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ng_dir')
    ap.add_argument('mame_dir')
    a = ap.parse_args()
    lut = mame_lookup()

    ng = {}
    for p in glob.glob(os.path.join(a.ng_dir, 'frame_[0-9]*.ppm')):
        ng[int(re.search(r'frame_(\d+)\.ppm$', p).group(1))] = p
    mame = {}
    for p in glob.glob(os.path.join(a.mame_dir, 'f*_%dx%d_*.raw' % (W, H))):
        mame[int(re.search(r'/f(\d+)_', p).group(1))] = p
    if not ng or not mame:
        sys.exit('no frames: %d from ng, %d from MAME' % (len(ng), len(mame)))
    ng_ids = sorted(ng)
    conv = {}
    for n in ng_ids:
        conv[n] = ng_to_mame(read_ppm(ng[n]), lut)
        if conv[n] is None:
                sys.exit('ng frame %d has a colour ng_vout cannot make' % n)

    def diff(n):
        return sum(1 for x, y in zip(conv[n], read_raw(mame[n])) if x != y)

    def torn(path):
        t = set()
        if os.path.exists(path):
            for ln in open(path):
                n, c = map(int, ln.split()[:2])
                if c:
                    t.add(n)
        return t
    ng_torn = torn(os.path.join(a.ng_dir, 'frame_writes.txt'))
    mame_torn = torn(os.path.join(a.mame_dir, 'writes.txt'))

    missing = [n for n in ng_ids if n not in mame]
    if missing:
        sys.exit('MAME has no frame %d' % missing[0])
    torn = ng_torn | mame_torn
    diffs = {n: diff(n) for n in ng_ids}
    redrawn = []
    for n in ng_ids:
        path = os.path.join(a.ng_dir, 'frame_mame_%d.ppm' % n)
        if diffs[n] and n in torn and os.path.exists(path):
            conv[n] = ng_to_mame(read_ppm(path), lut)
            if conv[n] is not None and diff(n) == 0:
                redrawn.append(n)
    equal = [n for n in ng_ids if diffs[n] == 0 or n in redrawn]
    bad = [n for n in ng_ids if diffs[n] and n not in torn]
    for n in ng_ids:
        if diffs[n] and n not in redrawn:
            print('frame %d: %d of %d pixels differ from MAME%s'
                  % (n, diffs[n], W * H, '' if n in bad else
                     ' (written during the picture by %s)'
                     % ' and '.join(m for m, t in (('ng', ng_torn), ('MAME', mame_torn)) if n in t)))
    print('%d of %d frames equal to MAME (%d written during the picture, %d of them equal); '
          '%d distinct colours in the last'
          % (len(equal), len(ng_ids), len(torn & set(ng_ids)), len([n for n in equal if n in torn]),
             len(set(conv[ng_ids[-1]]))))
    if redrawn:
        print('%d of the equal frames are so only when drawn from ng\'s VRAM in MAME\'s way: %s'
              % (len(redrawn), ', '.join(map(str, redrawn))))
    if bad:
        print('frames %s differ from MAME, though neither machine wrote VRAM while drawing them'
              % ', '.join(map(str, bad)))
    sys.exit(0 if not bad and len(equal) >= max(1, len(ng_ids) // 2) else 1)


if __name__ == '__main__':
    main()
