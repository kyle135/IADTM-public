#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The title's music, "Your Call Is Important To Us": metal that is out of tune and falls over itself, with somebody screaming in it.

A first version, for now (the author, 2027-01-01).

charon_metal.py <file.wav> writes it. All of it is arithmetic, but for two people who scream, both CC0: art/voice/ahhh.wav is "UncleSigmund - ahhh"
from commons.wikimedia.org, and woman.wav "Female Scream 1" from opengameart.org/node/147410. Two guitars, one to each side and neither in tune with the other,
a bass, drums that change their mind, and screams.
It is one loop in stereo, since what makes a guitar sound like this happens to all its strings at once: loop() gives both sides,
at RATE, and what rings on past the end is at the beginning. The sample engine plays them on two voices.
"""
import math, os, sys, wave
import numpy as np
RATE = 24414; FS = 2 * RATE                            # Of the loop, and of the work on it
BEAT = 60 / 196                                        # Fast
SCREAMS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "voice")
g = np.random.default_rng(66)
def hz(m): return 440 * 2 ** ((m - 69) / 12)
def band(x, *points):
    """An equaliser: points are (Hz, dB), straight lines between them."""
    f = np.fft.rfftfreq(len(x), 1 / FS); q, d = zip(*points); return np.fft.irfft(np.fft.rfft(x) * 10 ** (np.interp(np.log2(f + 1), np.log2(np.array(q) + 1), d) / 20), len(x))
def low(x, f): return band(x, (f * .8, 0), (f * 1.3, -12), (f * 3, -50), (f * 9, -90))
def noise(n): return g.standard_normal(n)
def put(a, t, x, v=1.0):
    """Adds x at t seconds; what goes past the end comes in at the beginning."""
    i = np.arange(len(x)) + int(t * FS); np.add.at(a, i % len(a), x * v)

# ---- Strings -------------------------------------------------------------------------------------------
_kept = {}
def pluck(m, s, mute):
    """A string: noise that goes round, a period at a time. mute: the hand lies on it."""
    k = m, s, mute
    if k not in _kept:
        f = hz(m); P = FS / f; N = int(P); n = int(s * FS); b = low(noise(N + 1), 1500 if mute else 3800); y = np.zeros(n + N + 2); y[:N + 1] = b; keep = (.0009 if mute else .32) ** (1 / f); w = .5 if mute else .32
        for i in range(N + 1, n + N + 2, N): e = min(i + N, len(y)); y[i:e] = keep * ((1 - w) * y[i - N:e - N] + w * y[i - N - 1:e - N - 1])
        y = y[N + 1:][:n]; r = np.arange(int(n * .98)) * (N + w) / P; j = np.minimum(r.astype(int), n - 2); y = y[j] * (1 - r + j) + y[j + 1] * (r - j); _kept[k] = y / np.abs(y).max() * np.minimum(1, np.minimum(np.arange(len(y)) / 30, (len(y) - np.arange(len(y))) / 300))
    return _kept[k]
def wobble(n, c):
    """How far to read ahead for a pitch that is bent by c cents around its own mean: a delay that swings."""
    d = np.cumsum(2 ** (c / 1200) - 1); return d - np.linspace(0, d[-1], n)
def amp(x, gain):
    """Too much of it, and a loudspeaker that has been kicked."""
    x = band(x, (60, -30), (110, -4), (700, 3), (2500, 6), (9000, 0)); x /= np.abs(x).max(); x = np.tanh(gain * x + .18) - math.tanh(.18); x = np.tanh(2.2 * band(x, (70, -16), (160, 0), (420, -3), (1800, 3), (5200, 0), (9000, -20)))
    return band(x, (55, -40), (85, 0), (125, 5), (400, -5), (900, -2), (2400, 5), (4200, 2), (6500, -14), (11000, -60))

# ---- Drums ---------------------------------------------------------------------------------------------
def t_(s): return np.arange(int(s * FS)) / FS
def kick(): t = t_(.22); return np.tanh(2.4 * np.sin(2 * np.pi * (50 * t + 2.1 * (1 - np.exp(-45 * t)))) * np.exp(-14 * t)) + .55 * band(noise(len(t)), (1500, -30), (3800, 0), (7000, -12)) * np.exp(-190 * t)
def snare(): t = t_(.3); return np.tanh(2.2 * (.8 * np.sin(2 * np.pi * (182 * t + .7 * (1 - np.exp(-60 * t)))) * np.exp(-19 * t) + band(noise(len(t)), (200, -24), (1700, 0), (7000, 2)) * np.exp(-15 * t) * .8))
def tom(f): t = t_(.42); return np.tanh(2 * np.sin(2 * np.pi * (f * t + 1.1 * (1 - np.exp(-22 * t)))) * np.exp(-8 * t)) + .2 * noise(len(t)) * np.exp(-130 * t)
def brass(s, k, f0):
    """Metal: many tones that have nothing to do with each other."""
    t = t_(s); x = sum(np.sign(np.sin(2 * np.pi * f0 * r * t + p)) for r, p in zip((1, 1.342, 1.483, 1.933, 2.546, 2.63, 3.17, 3.91), g.uniform(0, 6.28, 8))) / 5 + .8 * noise(len(t)); return band(x, (1500, -40), (4200, -4), (8000, 2), (11000, 0)) * np.exp(-k * t) * np.minimum(1, t / .0006)

# ---- Screams -------------------------------------------------------------------------------------------
def throat(n):
    """A person, recorded (CC0), into the same kind of amplifier as the guitars, but less of it."""
    with wave.open(f"{SCREAMS}/{n}.wav") as w: x = np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32768
    x = np.interp(np.arange(2 * len(x)) / 2, np.arange(len(x)), x); return np.tanh(3.2 * band(x, (200, -24), (600, 0), (2500, 4), (7000, 0)))

# ---- The piece -----------------------------------------------------------------------------------------
#    Sixteenths of a bar: a digit is a chug on that many semitones above the lowest string, with the hand on it; a capital rings on, A is 0; - goes on, . is silence
LOWEST = 33 - 2                                        # A whole tone below the lowest A that a guitar is tuned down to by people who mean it
R1 = "00.00.0D--00.0B-"; R2 = "00.00.0G--F-E-B-"; R3 = "00.00.00.00B--"                            # 16, 16, and a bar that is two short
SHAKY = "AAAABBBBAAAAGGGG", "BBBBAAAAHHHHGGGG", "AAAAGGGGFFFFBBBB", "MMMMLLLLKKKKGGGG"
HIGHER = "FFFFEEEEFFFFIIII", "HHHHGGGGHHHHLLLL", "FFFFEEEEFFFFIIII", "MMMMNNNNMMMMPPPP"
DOWN = "A-----..0.0.B---", "A---..00.0.0G---", "A-----..0.0.B---", "0.0.0.0.G-F-B-A-"
def bars():
    """(part, riff) a bar."""
    hook = [("blast", r) for r in SHAKY]            # The best of it, says the author: four fast bars with a scream over them, a dive, and the fall into a slow one
    return hook + [("fall", DOWN[0])] + hook + [("fall", DOWN[1])] + [("riff", R1), ("riff", R3)] + [("blast", r) for r in HIGHER] + [("down", r) for r in DOWN[:2]] + hook + hook + [("end", "A-..A-..AAAA....")]
def loop():
    """Both sides, at RATE, between -1 and 1."""
    plan = bars(); six = BEAT / 4; slow = {"down": 1.0}; total = sum(len(r) for _, r in plan) * six; n = int(total * RATE) * 2; total = n / FS
    left, right, bass, drums, voices = (np.zeros(n) for _ in range(5)); wide = np.zeros(n); at = 0.0; where = {}
    K, S_, C, C2, H, O, T = kick(), snare(), brass(1.9, 2.1, 410), brass(1.6, 2.6, 467), brass(.07, 60, 520), brass(.35, 9, 505), [tom(f) for f in (150, 112, 82)]; r = np.random.default_rng(13)
    hit = lambda a, i, x, v: put(a, at + i * six + r.uniform(-.004, .004), x, v * r.uniform(.85, 1.08))                # Nobody here is a machine
    b, was = -1, None
    for part, riff in plan:
        b = b + 1 if part == was else 0; was = part                                                                 # Which bar of its part
        where.setdefault(part, []).append(at); i = 0
        while i < len(riff):
            c = riff[i]; j = i + 1
            while j < len(riff) and riff[j] == "-": j += 1
            if c != ".":
                mute = c.isdigit(); up = int(c) if mute else ord(c) - 65; m = LOWEST + up + (12 if part == "blast" else 0); long = min(1.6, (j - i) * six * (1.0 if not mute else .95) + (.05 if j - i > 1 else 0))
                for a, d in ((left, 0), (right, 1)):
                    late = r.uniform(0, .007); notes = (0, 7, 12) if part != "blast" else (0, 6 if (i // 4) % 2 else 7, 13 if b % 2 else 12)      # And where it is fast, chords that nobody asked for
                    for q, k in enumerate(notes): put(a, at + i * six + late + .002 * q, pluck(m + k + .12 * d, round(long, 4), mute), (1, .8, .55)[q])
                put(bass, at + i * six, pluck(m - 12 + (12 if m - 12 < 21 else 0), round(long, 4), False), 1)
            i = j
        L = len(riff)
        if part == "riff":
            for i, c in enumerate(riff):
                if c not in ".-": hit(drums, i, K, .95)
                if i % 4 == 0: hit(wide, i, O, .30)
            [hit(drums, i, S_, .95) for i in (4, 12) if i < L]; hit(wide, 0, C, .55 if b % 2 == 0 else .2)
            if b % 4 == 3: [hit(drums, L - 6 + i, T[i // 2], .8) for i in range(6)]
        elif part == "blast":
            for i in range(L): hit(drums, i, K, .8 if i % 2 == 0 else .62); i % 2 and hit(drums, i, S_, .66); i % 2 == 0 and hit(wide, i, H if i % 4 else O, .32)
            hit(wide, 0, C if b % 2 else C2, .6); b % 4 == 3 and [hit(drums, 8 + i, S_, .5 + .06 * i) for i in range(8)]
        elif part in ("down", "fall"):
            hit(drums, 0, K, 1.1); hit(wide, 0, C, .6); hit(drums, 8, S_, 1.15); [hit(drums, i, K, .95) for i, c in enumerate(riff) if c not in ".-" and i]; [hit(wide, i, C2, .22) for i in (4, 12)]
        else: [(hit(drums, i, K, 1.1), hit(drums, i, S_, .9), hit(wide, i, C, .6)) for i in (0, 4, 8)]; [hit(drums, 8 + i, S_, .7) for i in range(4)]
        at += L * six
    # What is laid over it
    B_ = where["blast"]
    for t, who, v in ((B_[0], "ahhh", 1.0), (B_[12] + 8 * six, "woman", .9)): put(voices, t, throat(who), v)
    # Neither guitar is in tune, and each goes its own way
    swing = lambda x, c, w, k, seed: np.interp(np.arange(n) + wobble(n, c + w * np.sin(2 * np.pi * k * np.arange(n) / n + seed) + .5 * w * np.sin(2 * np.pi * (3 * k + 1) * np.arange(n) / n + 2 * seed)), np.arange(n), x, period=n)
    L_ = amp(swing(left, 0, 38, 9, 1.0), 26); R_ = amp(swing(right, 0, 46, 7, 3.1), 30); B = np.tanh(2.6 * low(bass / np.abs(bass).max() * 1.6, 900)); B = band(B, (30, -30), (48, 0), (110, 3), (400, -6), (2000, -18))
    V = voices + sum(k * np.roll(voices, int(d * FS)) for d, k in ((.09, .3), (.19, .22), (.31, .13), (.47, .08))); roomy = lambda x: x + sum(k * np.roll(low(x, 5000), int(d * FS)) for d, k in ((.017, .22), (.031, .17), (.053, .1)))
    e = lambda x: x / np.sqrt(np.mean(x[np.abs(x) > 1e-3] ** 2)); D = roomy(drums); parts = {'left': e(L_), 'right': e(R_), 'bass': e(B), 'drums': D, 'cymbals': wide, 'voice': V}; a = .36 * e(L_) + .05 * e(R_) + .16 * e(B) + .64 * D + .46 * wide + .84 * V; b = .05 * e(L_) + .36 * e(R_) + .16 * e(B) + .64 * D + .46 * np.roll(wide, 300) + .84 * np.roll(V, 500)
    loop.parts = parts; out = []
    for x in (a, b): x = np.tanh(1.05 * x); x = band(x, (28, -30), (40, 0), (9500, 0), (11300, -12), (12300, -70)); out.append(x[::2])
    top = max(np.abs(x).max() for x in out); return [x / top * .97 for x in out]
def write(path):
    l, r = loop(); q = np.stack([l, r], 1)
    with wave.open(path, "wb") as w: w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE); w.writeframes((q * 32767).astype("<i2").tobytes())
    return l, r
if __name__ == "__main__":
    l, r = write(sys.argv[1]); print(f"{len(l) / RATE:.1f} s, {4 * len(l) / 1e6:.1f} MB, loudness {20 * math.log10(np.sqrt(np.mean(l ** 2))):.1f} and {20 * math.log10(np.sqrt(np.mean(r ** 2))):.1f} dB, both sides alike {np.corrcoef(l, r)[0, 1]:.2f}")
