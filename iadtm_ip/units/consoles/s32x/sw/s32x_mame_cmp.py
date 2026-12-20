#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare a recording of s32x (sw/s32x_play.cpp) with MAME's 32x driver. Gate 6.

Every recorded frame of ours is looked up among MAME's by its pixels. A pixel is equal if
MAME's byte is what it makes of our 5-bit colour, as a 32X colour or as a Mega Drive level.
The two machines are not in step (MAME charges the SH-2s no waits), so a frame may match at
any lag; the one nearest the last is taken. Prints the runs of frames with the same result,
and for a run without a match the nearest frame and how many pixels differ. --ignore leaves a
rectangle out, for a counter that depends on the speed of the machine.

usage: s32x_mame_cmp.py <our dir> <MAME dir> [--window FRAMES] [--ignore X0,Y0,X1,Y1]...
"""
import argparse
import os
import numpy as np

LEVELS = [0, 29, 52, 70, 87, 101, 116, 130, 144, 158, 172, 187, 206, 228, 255]


def recording(path, size):
    """{frame: (width, height, array)}; a frame that the run has not finished is left out."""
    out = {}
    with open(path, 'rb') as f:
        while True:
            line = f.readline()
            if not line:
                return out
            n, w, h = map(int, line.split())
            data = f.read(w * h * size)
            if len(data) < w * h * size:
                return out
            out[n] = (w, h, np.frombuffer(data, np.uint8).reshape(h, w, size))


def tables():
    """Our value -> MAME's byte: as a 32X colour, as a Mega Drive level (or the first again)."""
    mars = np.array([v << 3 | v >> 2 for v in range(32)], np.uint8)
    md = mars.copy()
    for lv in range(15):
        md[lv << 1 | lv >> 3] = LEVELS[lv]
    return mars, md


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('ours')
    ap.add_argument('mame')
    ap.add_argument('--window', type=int, default=400)
    ap.add_argument('--ignore', action='append', default=[])
    a = ap.parse_args()
    ours = recording(os.path.join(a.ours, 'frames.raw'), 3)
    mame = {n: (w, h, p[:, :, 2::-1]) for n, (w, h, p) in recording(os.path.join(a.mame, 'frames.raw'), 4).items()}
    for box in a.ignore:
        x0, y0, x1, y1 = map(int, box.split(','))
        for rec in (ours, mame):
            for n, (w, h, p) in rec.items():
                p = p.copy()
                p[y0:y1, x0:x1] = 0
                rec[n] = (w, h, p)
    mars, md = tables()
    keys, distinct = {}, []                     # MAME's different pictures, each with its frames
    for n, (w, h, p) in mame.items():
        k = (w, h, p.tobytes())
        if k not in keys:
            keys[k] = len(distinct)
            distinct.append((w, h, p, []))
        distinct[keys[k]][3].append(n)

    lag, runs, seen = 0, [], {}
    for n, (w, h, p) in ours.items():
        k = (w, h, p.tobytes())
        if k not in seen:
            x, y = mars[p], md[p]
            found, best = [], (10 ** 9, 0)
            for (mw, mh, mp, at) in distinct:
                if (mw, mh) != (w, h):
                    continue
                miss = int((((mp != x) & (mp != y)).any(axis=2)).sum())
                if miss == 0:
                    found += at
                elif miss < best[0]:
                    best = (miss, at[0])
            seen[k] = (sorted(found), best)
        found, best = seen[k]
        found = [m for m in found if abs(m - n) <= a.window]
        if found:
            lag = min((m - n for m in found), key=lambda d: abs(d - lag))
            res = ('same', lag)
        else:
            res = ('DIFFERENT', best)
        flat = len(np.unique(p.reshape(-1, 3), axis=0)) == 1
        if runs and runs[-1][2] == res and runs[-1][3] == flat:
            runs[-1][1] = n
        else:
            runs.append([n, n, res, flat])
    good = sum(b - f + 1 for f, b, r, _ in runs if r[0] == 'same')
    for f, b, r, flat in runs:
        what = f'as MAME\'s frame {r[1]:+d}' if r[0] == 'same' else \
            (f'no match; nearest MAME frame {r[1][1]}, {r[1][0]} pixels differ' if r[1][1] else 'no match of this size')
        print(f'  {f:5d}-{b:<5d} {what}{" (one colour)" if flat else ""}')
    print(f'{good} of {len(ours)} frames are in MAME\'s recording, {len(seen)} different pictures')


if __name__ == '__main__':
    main()
