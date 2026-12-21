#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare a commercial game's pictures in ng with MAME's (Gate 9).

ng_game_tb writes a picture every so many frames (<prefix>_<n>.ppm), and MAME, given the
same input, the pictures around each (<mame dir>/fNNNNN.raw, from sw/ng_mame_game.lua). The
two do not stay on the same frame: ng waits on the raster and on /DTACK where MAME does not,
so a game's program can be a few frames ahead or behind. So each of ng's pictures, given
MAME's colours (see ng_mame_cmp.py), is compared with each of MAME's near it, and the closest
is reported: its distance in frames, and the pixels that differ. A game that draws random
numbers can go its own way after a while; look at the pictures then.

Exit status 0 when at least --equal of ng's pictures equal one of MAME's (default 0.5).

usage: ng_game_cmp.py <ng prefix> <mame dir> [--equal F]
"""
import argparse
import glob
import os
import re
import sys

from ng_mame_cmp import H, W, mame_lookup


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ng_prefix')
    ap.add_argument('mame_dir')
    ap.add_argument('--equal', type=float, default=0.5)
    a = ap.parse_args()
    lut = mame_lookup()
    # An 8-bit colour of ng_vout (six bits, the top two repeated) to MAME's: the dark bit is
    # the pixel's, so the low bit of its three channels
    to_mame = [[lut[(c >> 2) >> 1][1 - ((c >> 2) & 1)] for c in range(256)]][0]
    table = bytes(int(v) for v in to_mame)

    mame = {}
    for p in glob.glob(os.path.join(a.mame_dir, 'f*.raw')):
        mame[int(re.search(r'f(\d+)\.raw$', p).group(1))] = p
    shots = {}
    for p in glob.glob(a.ng_prefix + '_*.ppm'):
        shots[int(re.search(r'_(\d+)\.ppm$', p).group(1))] = p
    if not mame or not shots:
        sys.exit('no pictures: %d from ng, %d from MAME' % (len(shots), len(mame)))
    size = W * H
    equal = compared = 0
    for n in sorted(shots):
        near = [m for m in mame if abs(m - n) <= 30]
        if not near:
            continue
        compared += 1
        with open(shots[n], 'rb') as f:
            ng = f.read()[-3 * size:].translate(table)
        best = None
        for m in sorted(near, key=lambda m: (abs(m - n), m)):
            with open(mame[m], 'rb') as f:
                raw = f.read()
            rgb = bytearray(3 * size)
            rgb[0::3], rgb[1::3], rgb[2::3] = raw[2::4], raw[1::4], raw[0::4]
            if bytes(rgb) == ng:
                best = (0, m)
                break
            d = sum(1 for i in range(0, 3 * size, 3) if rgb[i:i + 3] != ng[i:i + 3])
            if best is None or d < best[0]:
                best = (d, m)
        equal += best[0] == 0
        print('frame %5d: %s MAME frame %d (%+d)%s' % (
            n, 'equal to' if best[0] == 0 else 'closest to', best[1], best[1] - n,
            '' if best[0] == 0 else ', %d of %d pixels differ' % (best[0], size)))
    print('%d of %d pictures equal one of MAME\'s' % (equal, compared))
    sys.exit(0 if compared and equal >= a.equal * compared else 1)


if __name__ == '__main__':
    main()
