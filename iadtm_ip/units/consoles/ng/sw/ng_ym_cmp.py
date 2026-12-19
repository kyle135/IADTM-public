#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare the YM2610 writes ng's Z80 makes with those MAME's makes (Gate 9).

ng's are <ng dir>/frame_ym.txt, which ng_cart_tb writes: master clocks (24 MHz) from
reset, port 0-3, data in hex. MAME's are <mame dir>/ym.txt from sw/ng_mame_dump.lua:
seconds from reset, port, data. Each is turned into register writes (bank, register,
data), through the address each bank's address port holds.

The two must be the same writes in the same order, with two allowances:
  - port A register $27 (timer control) is left out of the order and only counted: the
    driver writes it from its timer interrupt, which can fall between any two others;
  - the runs end at slightly different points, so writes in the last --tail ms (default
    17, a frame) of the longer list may be missing from the other.
The time of each write may differ by at most --max-lag ms (default 17). ng_snd_replay_tb
then checks the sound those writes make.

usage: ng_ym_cmp.py <ng frame dir> <mame dir> [--max-lag MS] [--tail MS]
"""
import argparse
import os
import sys

TIMER = (0, 0x27)


def read(path, scale):
    """[(ms, bank, register, data)] of every register write."""
    adr, out = [0, 0], []
    if not os.path.exists(path):
        return out
    for line in open(path):
        t, port, dat = line.split()
        port, dat = int(port), int(dat, 16)
        if port & 1 == 0:
            adr[port >> 1] = dat
        else:
            out.append((float(t) * scale, port >> 1, adr[port >> 1], dat))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ng_dir')
    ap.add_argument('mame_dir')
    ap.add_argument('--max-lag', type=float, default=17.0, help='ms')
    ap.add_argument('--tail', type=float, default=17.0, help='ms')
    a = ap.parse_args()
    if not os.path.exists(os.path.join(a.mame_dir, 'ym.txt')):
        sys.exit('%s/ym.txt is missing' % a.mame_dir)
    ng = read(os.path.join(a.ng_dir, 'frame_ym.txt'), 1e3 / 24e6)
    mame = read(os.path.join(a.mame_dir, 'ym.txt'), 1e3)
    timers = [sum(w[1:3] == TIMER for w in v) for v in (ng, mame)]
    end = max([w[0] for w in ng + mame], default=0.0)
    ng, mame = ([w for w in v if w[1:3] != TIMER] for v in (ng, mame))

    n = min(len(ng), len(mame))
    for i in range(n):
        if ng[i][1:] != mame[i][1:]:
            print('write %d differs: ng %.3f ms bank %d $%02X = $%02X, MAME %.3f ms bank %d $%02X = $%02X'
                  % ((i,) + ng[i] + mame[i]))
            sys.exit(1)
    rest = (ng if len(ng) > n else mame)[n:]
    if rest and rest[0][0] < end - a.tail:
        print('only %s makes write %d: %.3f ms bank %d $%02X = $%02X'
              % (('ng' if len(ng) > n else 'MAME', n) + rest[0]))
        sys.exit(1)
    if n == 0:
        print('no YM2610 writes but the timer\'s (%d in ng, %d in MAME)' % tuple(timers))
        return
    lag = [m[0] - w[0] for w, m in zip(ng, mame)]
    print('YM2610: the same %d writes in the same order, MAME\'s %.3f to %.3f ms after ng\'s; '
          'timer writes %d in ng, %d in MAME' % ((n, min(lag), max(lag)) + tuple(timers)))
    if max(map(abs, lag)) > a.max_lag:
        print('more than %g ms apart' % a.max_lag)
        sys.exit(1)


if __name__ == '__main__':
    main()
