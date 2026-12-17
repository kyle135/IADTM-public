#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare a recording of md (sw/md_play.cpp) with MAME's (sw/md_mame_dump.lua). Gate 9.

Frames. Every recorded md frame is looked up among MAME's frames by its pixels. MAME draws
the VDP's levels as the bytes in LEVELS, one to one, so equal means equal pixel for pixel.
The two machines need not be in step: MAME charges the 68000 nothing for DMA, a full FIFO
or the Z80's window (`make timing_check` measures it), so a program that just misses a
V-interrupt on md may make it on MAME, and is a frame behind from there on. So a frame
passes when
  - MAME shows the same picture within --max-lag frames of it, or
  - the frame before and the frame after it are in MAME's recording at most two frames
    apart: the program was caught halfway through an update (counted as "split").
Frame 1 is left out: reset is inside it. So are frames in which the line width changes
(md_play then gives them other than 224 lines). A still picture matches at many lags; the one
nearest the last is taken.

Sound. Samples can't be compared in a game: its sound driver runs at other moments. For
each second, MAME's sound is taken at the lag the frames have there, and both are reduced
to levels in third-octave bands, 60 Hz to 14 kHz. After one gain for the whole run is taken
out (MAME's output is about half as loud), the figure is the RMS difference in dB over the
bands within 30 dB of the loudest. The median second must be within --max-bands dB. The
same figure against MAME's other seconds is printed, to show what "different" looks like.
MAME also mixes the PSG about 4 dB louder against the YM2612 than md, which takes Genesis
Plus GX's balance, matched to a console.

usage: md_mame_cmp.py <md dir> <mame dir> [--max-lag FRAMES] [--max-bad FRAMES]
                      [--max-bands DB] [--no-sound]
"""
import argparse
import array
import cmath
import hashlib
import math
import operator
import os
import sys
import wave

# MAME's byte for each level 0-14 of the VDP's DAC (even: the normal palette).
LEVELS = [0, 29, 52, 70, 87, 101, 116, 130, 144, 158, 172, 187, 206, 228, 255]
SAMPLES_PER_FRAME = 896040 / 1008
RATE = 53267
FFT = 4096
SILENT = 400                    # Mean square of left + right: an RMS of 20


#--- frames ------------------------------------------------------------------------------
def frames(path, pixel):
    """Yield (frame, width, height, pixels) of a recording of `pixel` bytes a pixel."""
    with open(path, 'rb') as f:
        while True:
            line = f.readline()
            if not line:
                return
            n, w, h = map(int, line.split())
            data = f.read(w * h * pixel)
            if len(data) < w * h * pixel:
                return
            yield n, w, h, data


def rgb(argb):
    out = bytearray(len(argb) // 4 * 3)
    out[0::3], out[1::3], out[2::3] = argb[2::4], argb[1::4], argb[0::4]
    return bytes(out)


def digest(w, data):
    return hashlib.md5(b'%d ' % w + data).digest()


def listing(v):
    return ' '.join(map(str, v[:40])) + (' ...' if len(v) > 40 else '')


def compare_frames(md_dir, mame_dir, max_lag, max_bad):
    table = bytes(LEVELS) + bytes(256 - len(LEVELS))
    where, used, last = {}, set(), 0
    for n, w, _, data in frames(os.path.join(mame_dir, 'frames.raw'), 4):
        data = rgb(data)
        used.update(data)
        where.setdefault(digest(w, data), []).append(n)
        last = n
    if not used <= set(LEVELS):
        print('MAME draws colour bytes that are not in LEVELS: %s' % sorted(used - set(LEVELS)))

    ours, changed = [], []
    for n, w, h, data in frames(os.path.join(md_dir, 'frames.raw'), 3):
        if h != 224:
            changed.append(n)
        elif n > 1:
            ours.append((n, where.get(digest(w, data.translate(table)), [])))
    lag, bad, split, steps, lags = 0, [], [], [], {}
    for i, (n, at) in enumerate(ours):
        at = [m - n for m in at if abs(m - n) <= max_lag]
        if at:
            new = min(at, key=lambda x: abs(x - lag))
            if new != lag or not steps:
                steps.append((n, new))
                lag = new
        elif (0 < i < len(ours) - 1 and ours[i - 1][0] == n - 1 and ours[i + 1][0] == n + 1
              and any(0 < b - a <= 2 and abs(b - n) <= max_lag for a in ours[i - 1][1] for b in ours[i + 1][1])):
            split.append(n)
        else:
            bad.append(n)
            continue
        lags[n] = lag
    print('frames: %d compared with MAME\'s %d: %d equal, %d split, %d different'
          % (len(ours), last, len(ours) - len(bad) - len(split), len(split), len(bad)))
    print('  md is behind by (from frame: frames)  ' + '  '.join('%d: %d' % (n, -x) for n, x in steps))
    if changed:
        print('  width changes in: ' + listing(changed))
    if split:
        print('  split: ' + listing(split))
    if bad:
        print('  different: ' + listing(bad))
    ahead = [n for (n, x), (_, p) in zip(steps[1:], steps) if x > p]
    if ahead:
        print('  md gains on MAME at ' + listing(ahead))
    return len(bad) <= max_bad, lags


#--- sound -------------------------------------------------------------------------------
def read_wav(path):
    w = wave.open(path)
    assert w.getnchannels() == 2 and w.getsampwidth() == 2 and w.getframerate() == RATE, path
    a = array.array('h', w.readframes(w.getnframes()))
    return list(map(operator.add, a[0::2], a[1::2]))


def dot(a, b):
    return sum(map(operator.mul, a, b))


def flat(x):
    m = sum(x) / len(x)
    return [v - m for v in x]


def fft(x):
    """In-place radix-2 of a list of complex numbers, slices for speed."""
    n = len(x)
    if n == 1:
        return x
    even, odd = fft(x[0::2]), fft(x[1::2])
    t = list(map(operator.mul, TWIDDLE[n], odd))
    return list(map(operator.add, even, t)) + list(map(operator.sub, even, t))


TWIDDLE = {}
_n = 2
while _n <= FFT:
    TWIDDLE[_n] = [cmath.exp(-2j * cmath.pi * k / _n) for k in range(_n // 2)]
    _n *= 2
WINDOW = [0.5 - 0.5 * math.cos(2 * math.pi * i / FFT) for i in range(FFT)]
BANDS = []
_f = 60.0
while _f < 14000:
    BANDS.append((int(_f * FFT / RATE) + 1, max(int(_f * FFT / RATE) + 2, int(_f * 2 ** (1 / 3) * FFT / RATE) + 1)))
    _f *= 2 ** (1 / 3)


def bands(x):
    """The mean square of x over all the bands, and the level in each in dB."""
    x = flat(x)
    total = [0.0] * len(BANDS)
    blocks = len(x) // FFT
    for at in range(0, blocks * FFT, FFT):
        s = fft(list(map(operator.mul, map(complex, x[at:at + FFT]), WINDOW)))
        p = [abs(v) ** 2 for v in s[:FFT // 2]]
        for i, (a, b) in enumerate(BANDS):
            total[i] += sum(p[a:b])
    return sum(total) * 2 / (0.375 * FFT * FFT * blocks), [10 * math.log10(v + 1) for v in total]


def distance(a, b, gain):
    top = max(a)
    d = [(x - y - gain) ** 2 for x, y in zip(a, b) if x > top - 30 or y + gain > top - 30]
    return math.sqrt(sum(d) / len(d))


def median(v):
    return sorted(v)[len(v) // 2]


def compare_bands(md, mm, lags, limit):
    pairs = []
    quiet = one_sided = 0
    for start in range(0, max(1, len(md) - RATE // 2), RATE):
        n = int(start / SAMPLES_PER_FRAME) + 30
        lag = lags.get(n, 0)
        a = md[start:start + RATE]
        at = max(0, int(start + lag * SAMPLES_PER_FRAME))
        b = mm[at:at + len(a)]
        if len(b) < FFT or len(a) < FFT:
            continue
        (px, x), (py, y) = bands(a), bands(b)
        if min(px, py) < SILENT and max(px, py) < 20 * SILENT:
            quiet += 1
        elif min(px, py) < SILENT:
            one_sided += 1
            print('  second %d is silent in %s only' % (start // RATE, 'md' if px < py else 'MAME'))
        else:
            pairs.append((start // RATE, x, y))
    if not pairs:
        print('sound: silent in both' if not one_sided else 'sound: in one of them only')
        return one_sided == 0
    gain = median([sum(x) / len(x) - sum(y) / len(y) for _, x, y in pairs])
    d = [distance(x, y, gain) for _, x, y in pairs]
    other = [distance(x, y2, gain) for i, (_, x, _) in enumerate(pairs)
             for j, (_, _, y2) in enumerate(pairs) if i != j]
    print('sound: %d seconds (%d silent); md is %+.1f dB from MAME; band levels differ by %.1f dB (median), %.1f dB (worst)%s'
          % (len(pairs) + quiet, quiet, gain, median(d), max(d),
             '; %.1f dB against other seconds' % median(other) if other else ''))
    print('  by second: ' + ' '.join('%d:%.1f' % (s, v) for (s, _, _), v in zip(pairs, d)))
    return median(d) <= limit and one_sided <= len(pairs) // 10


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('md_dir')
    ap.add_argument('mame_dir')
    ap.add_argument('--max-lag', type=int, default=120, help='frames')
    ap.add_argument('--max-bad', type=int, default=0, help='frames allowed to differ')
    ap.add_argument('--max-bands', type=float, default=3.0, help='dB')
    ap.add_argument('--no-sound', action='store_true')
    a = ap.parse_args()
    ok, lags = compare_frames(a.md_dir, a.mame_dir, a.max_lag, a.max_bad)
    if not a.no_sound:
        ok = compare_bands(read_wav(os.path.join(a.md_dir, 'sound.wav')),
                           read_wav(os.path.join(a.mame_dir, 'sound.wav')), lags, a.max_bands) and ok
    print('PASS' if ok else 'FAIL')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
