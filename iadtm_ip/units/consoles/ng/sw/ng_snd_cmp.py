#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare ng's sound with MAME's (Gate 9).

ng's sound is the file that ng_snd_replay_tb writes when it plays MAME's YM2610 writes,
at MAME's times, into ng's chip and mix: signed decimal pairs, left and right, one line
per sample (24 MHz / 432, 55,555.6 Hz). So neither the CPUs nor the point of a frame at
which each system starts changes the result; sw/ng_ym_cmp.py compares the writes.
(ng_cart_tb's frame_snd.txt, the whole system's sound, has the same form.)
MAME's is the WAV file MAME 0.242 writes with -wavwrite at -samplerate 55556.

The two cannot be equal sample for sample: MAME mixes the YM2610's outputs as floats
and resamples them to its output rate. So the comparison is of the signal, over the span where
either is louder than -60 dBFS: MAME's output is lined up with ng's at the lag that
correlates them best, scaled by the gain that fits it best to ng's, and then
  - the lag must be at most --max-lag ms (default 0.1, about 5 samples),
  - the gain at most --max-gain dB (default 1) either way, as the mix's levels are
    ymfm's and MAME's routing with known differences (see the README's Gate 8
    decisions), not a measurement, and
  - what is left must be at least --min-snr dB (default 20) below MAME's level.
Silence in both passes; sound in only one fails.

usage: ng_snd_cmp.py <ng sound file> <mame wav> [--max-lag MS] [--max-gain DB] [--min-snr DB]
"""
import argparse
import math
import struct
import sys
import wave

RATE = 24e6 / 432


def read_ng(path):
    v = list(map(int, open(path).read().split()))
    return v[0::2], v[1::2]


def read_wav(path):
    w = wave.open(path)
    assert w.getnchannels() == 2 and w.getsampwidth() == 2, path
    rate = w.getframerate()
    b = w.readframes(w.getnframes())
    n = len(b) // 4
    s = struct.unpack('<%dh' % (2 * n), b[:4 * n])
    return list(s[0::2]), list(s[1::2]), rate


def active(ch_l, ch_r, floor):
    """First and last sample index louder than floor, or None."""
    idx = [i for i in range(len(ch_l)) if abs(ch_l[i]) > floor or abs(ch_r[i]) > floor]
    return (idx[0], idx[-1]) if idx else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ng_snd')
    ap.add_argument('mame_wav')
    ap.add_argument('--max-lag', type=float, default=0.1, help='ms')
    ap.add_argument('--max-gain', type=float, default=1.0, help='dB')
    ap.add_argument('--min-snr', type=float, default=20.0, help='dB')
    a = ap.parse_args()

    nl, nr = read_ng(a.ng_snd)
    ml, mr, rate = read_wav(a.mame_wav)
    if abs(rate - RATE) > 1:
        sys.exit('MAME wrote %d Hz; run it with -samplerate 55556' % rate)
    n = min(len(nl), len(ml))
    nl, nr, ml, mr = nl[:n], nr[:n], ml[:n], mr[:n]
    floor = 32768 * 10 ** (-60 / 20)
    na, ma = active(nl, nr, floor), active(ml, mr, floor)
    if na is None and ma is None:
        print('silent in both over %d samples (%.2f s)' % (n, n / RATE))
        return
    if na is None or ma is None:
        print('sound only in %s (%s silent over %d samples)'
              % ('MAME' if na is None else 'ng', 'ng' if na is None else 'MAME', n))
        sys.exit(1)

    # MAME's sample i + lag against ng's sample i, over the active span.
    lo, hi = min(na[0], ma[0]), max(na[1], ma[1]) + 1
    max_lag = int(a.max_lag * 1e-3 * RATE)

    def pairs(lag):
        for i in range(lo, hi):
            j = i + lag
            if 0 <= j < n:
                yield nl[i], nr[i], ml[j], mr[j]
            else:
                yield nl[i], nr[i], 0, 0

    def corr(lag):
        return sum(x * u + y * v for x, y, u, v in pairs(lag))
    lag = max(range(-max_lag, max_lag + 1), key=corr)

    nn = mm = nm = 0.0
    for x, y, u, v in pairs(lag):
        nn += x * x + y * y
        mm += u * u + v * v
        nm += x * u + y * v
    g = nm / nn if nn else 0.0
    err = mm - 2 * g * nm + g * g * nn        # sum of (m - g n)^2
    snr = 10 * math.log10(mm / err) if err > 0 else float('inf')
    gain_db = 20 * math.log10(g) if g > 0 else float('-inf')
    lag_ms = lag / RATE * 1e3
    print('sound in ng from %.1f ms to %.1f ms, in MAME from %.1f ms to %.1f ms; MAME lags '
          'by %d samples (%.2f ms), its level is %+.2f dB from ng\'s, and the rest is %.1f dB '
          'below it' % (na[0] / RATE * 1e3, na[1] / RATE * 1e3, ma[0] / RATE * 1e3,
                        ma[1] / RATE * 1e3, lag, lag_ms, gain_db, snr))
    ok = abs(lag_ms) <= a.max_lag and abs(gain_db) <= a.max_gain and snr >= a.min_snr
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
