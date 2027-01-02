#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The sound of Greek's first game, all made from arithmetic: instruments, the hospital's waiting room music "Someone
Will Be With You Shortly", and the effects of the fight. charon_scene_image.py puts it into scene.bin, where
sw/greek_sound.h plays it on the sample engine:

    0  address of the instruments, 4 words each: address of the samples, how many, LOOP and STEP of the sample engine as played as it is
    1  address of the score     2  its events    3  its length in eighths
    4  address of the moods, a word for each picture
    5  address of the effects   6  how many

An event of the score is {eighth 31:16, eighths that it lasts 15:12, 0 to its end; part 11:8; instrument 7:0}, STEP, and
{left, right}. Parts: 0 bass, 1 guitar, 2 strings, 3 the tune, 4 shaker, 5 kick, 6 rim, 7 brush. A mood is {what all steps are
multiplied with 31:16, 8000h is 1; speed 15:8, 80h is 1; loudness 7:4, of 16; on Lyssa 3; how far the hospital has fallen
apart 2:0}. An effect is {picture 31:8, instrument 7:0}, {voice 31:28, STEP 19:0} and
{left, right}, in the order of the pictures. His gun has voice 13. All else shares 14 and 15; what matters more
may cut off what matters less, and what finds no voice isn't heard.
"""
import math, struct
import numpy as np
RATE, FS, PIC = 24414, 48828, 59.52                    # Of the samples, of the output; pictures a second
g = np.random.default_rng(7)
def hz(m): return 440 * 2 ** ((m - 69) / 12)
def t_(s): return np.arange(int(s * RATE)) / RATE
def low(x, f):
    """One pole, twice."""
    a = 1 - math.exp(-2 * math.pi * f / RATE)
    for _ in range(2):
        y = 0.0; o = np.empty_like(x)
        for i, v in enumerate(x.tolist()): y += a * (v - y); o[i] = y
        x = o
    return x
def room(x, wet=.16, s=.5):
    n = int(s * RATE); t = np.arange(n) / RATE; ir = np.random.default_rng(3).standard_normal(n) * np.exp(-t * 9) * np.minimum(1, t / .012); ir = low(ir, 3800); ir *= wet / math.sqrt((ir ** 2).sum())
    m = len(x) + n; k = 1 << (m - 1).bit_length(); y = np.fft.irfft(np.fft.rfft(x, k) * np.fft.rfft(ir, k), k)[:m]; y[:len(x)] += x; return y
def fade(x, s=.03): n = int(s * RATE); x = x.copy(); x[-n:] *= np.linspace(1, 0, n); return x
def norm(x, p=.9): return x * p / np.abs(x).max()
def vibes(m):
    t = t_(2.4); f = hz(m); x = np.sin(2 * np.pi * f * t) * np.exp(-1.5 * t) + .34 * np.sin(2 * np.pi * 4 * f * t) * np.exp(-7 * t) + .1 * np.sin(2 * np.pi * 10 * f * t) * np.exp(-26 * t) * (10 * f < RATE / 2)
    return x * (1 + .22 * np.sin(2 * np.pi * 5.2 * t)) * np.minimum(1, t / .002)
def flute(m):
    t = t_(2.2); f = hz(m); v = .0045 * np.sin(2 * np.pi * 5 * t) * np.clip((t - .25) * 3, 0, 1); p = 2 * np.pi * f * (t + np.cumsum(v) / RATE); e = np.minimum(1, t / .06) * np.where(t > 1.5, np.exp(-(t - 1.5) * 5), 1); n = low(g.standard_normal(len(t)), 2600)
    return (np.sin(p) + .32 * np.sin(2 * p) + .12 * np.sin(3 * p) + .05 * np.sin(4 * p) + .22 * n * (1 + 3 * np.exp(-t * 28))) * e
def string(m, s, bright, decay):
    """A plucked one: noise going round in a loop that dulls it."""
    f = hz(m); n = RATE / f; N = int(n - .5); fr = n - .5 - N; b = low(g.uniform(-1, 1, N + 2), bright).tolist(); out = np.empty(int(s * RATE)); buf = b[:]; L = len(buf); i = 0; k = decay ** (1 / f)
    for j in range(len(out)): a, c = buf[i], buf[(i + 1) % L]; out[j] = a; buf[i] = k * (.5 * a + .5 * c); i = (i + 1) % L
    x = out; r = f * (N + 2 - .5) / RATE; q = np.arange(int(len(x) / r) - 1) * r; j = q.astype(int); w = q - j; x = x[j] * (1 - w) + x[j + 1] * w                  # Into tune
    return x * np.minimum(1, np.arange(len(x)) / 40)
def guitar(m): return string(m, 1.3, 2600, .12)
def bass(m): t = t_(1.3); f = hz(m); e = np.exp(-2.3 * t) * np.minimum(1, t / .006); return (np.sin(2 * np.pi * f * t) + .5 * np.sin(4 * np.pi * f * t) * np.exp(-3 * t) + .18 * np.sin(6 * np.pi * f * t) * np.exp(-6 * t)) * e + .1 * low(g.standard_normal(len(t)), 900) * np.exp(-60 * t)
def pad(m):
    """Strings, held: the whole sample goes round, so all its parts fit into it a whole number of times."""
    s = 2.0; t = t_(s); f = hz(m); x = np.zeros(len(t))
    for d, a in ((-.9, 1), (0, 1), (.8, 1)):
        for h in range(1, 9): k = round((f * h + d * h) * s); x += a * math.exp(-h * .42) / h ** .4 * np.sin(2 * np.pi * k * t / s + g.uniform(0, 6.28))
    return x
def shaker(): t = t_(.13); x = g.standard_normal(len(t)); return (x - low(x, 5200)) * np.minimum(1, t / .025) * np.exp(-34 * t)
def rim(): t = t_(.12); return np.sin(2 * np.pi * 1720 * t) * np.exp(-55 * t) + .6 * np.sin(2 * np.pi * 820 * t) * np.exp(-70 * t) + .3 * g.standard_normal(len(t)) * np.exp(-240 * t)
def kick(): t = t_(.3); return np.sin(2 * np.pi * (52 * t + 1.6 * (1 - np.exp(-32 * t)))) * np.exp(-13 * t)
def brush(): t = t_(.3); x = g.standard_normal(len(t)); return (low(x, 5200) - low(x, 700)) * np.minimum(1, t / .02) * np.exp(-15 * t)
def boom(): t = t_(.6); return np.tanh(2.6 * np.sin(2 * np.pi * (43 * t + 2.6 * (1 - np.exp(-24 * t)))) * np.exp(-6 * t) + .3 * g.standard_normal(len(t)) * np.exp(-60 * t))
#          how, the notes that are sampled, wet, goes round
TONES = {"vibes": (vibes, (67, 74, 81), .22, 0), "flute": (flute, (70, 77), .25, 0), "guitar": (guitar, (52, 58, 64, 70), .16, 0), "bass": (bass, (31, 38, 45), .05, 0), "pad": (pad, (55, 62, 69, 76), 0, 1)}
HITS = {"shaker": (shaker, .08), "rim": (rim, .2), "kick": (kick, .05), "brush": (brush, .12), "boom": (boom, .15)}
def instruments():
    """name: [(note at which it is played as it is, the sample, whether it goes round)]"""
    out = {n: [(m, norm(fade(room(f(m), wet)) if wet else f(m)), loop) for m in notes] for n, (f, notes, wet, loop) in TONES.items()}
    out.update({n: [(60, norm(fade(room(f(), wet, .3))), 0)] for n, (f, wet) in HITS.items()}); return out

# ---- The tune: "Someone Will Be With You Shortly" ------------------------------------------------------
STEP, BAR = 14, 8                                      # Pictures an eighth, eighths a bar: about 128 beats a minute
N = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
def note(s): return 12 * (int(s[-1]) + 1) + N[s[0]] + {"#": 1, "b": -1}.get(s[1:-1], 0)
#          bass and its fifth, four notes of the guitar, two of the strings
CHORDS = {"Fmaj7": ("F2 C2", "E3 A3 C4 G4", "A4 E5"), "F6": ("F2 C2", "D3 A3 C4 F4", "A4 D5"), "Gm7": ("G2 D2", "F3 Bb3 D4 A4", "Bb4 F5"), "C7": ("C2 G2", "E3 Bb3 D4 A4", "Bb4 E5"), "D7b9": ("D2 A2", "F#3 C4 Eb4 A4", "C5 F#5"),
          "Bbmaj7": ("Bb1 F2", "D3 A3 C4 F4", "A4 D5"), "Bbm6": ("Bb1 F2", "Db3 G3 Bb3 F4", "G4 Db5"), "Am7": ("A1 E2", "E3 G3 C4 G4", "G4 C5"), "G7": ("G2 D2", "F3 A3 B3 E4", "B4 F5")}
HARMONY = {"A": "Fmaj7 Fmaj7 Gm7 C7 Fmaj7 D7b9 Gm7 C7", "Z": "Fmaj7 Fmaj7 Gm7 C7 Fmaj7 D7b9 Gm7,C7 F6", "B": "Bbmaj7 Bbm6 Am7 D7b9 Gm7 G7 Gm7 C7"}
#          for each bar: note, the eighth on which it begins, how many it lasts
AIR = {"A": "A4 0 3 C5 3 2 E5 5 4 | D5 1 1 C5 2 1 A4 3 5 | Bb4 0 3 D5 3 2 F5 5 4 | E5 1 1 D5 2 1 Bb4 3 5 | A4 0 2 G4 2 1 A4 3 2 C5 5 1 E5 6 2 | Eb5 0 3 C5 3 2 A4 5 1 F#4 6 2 | G4 0 1 A4 1 1 Bb4 2 1 D5 3 3 F5 6 2 | E5 0 3 Db5 3 2 C5 5 3",
       "Z": "A4 0 3 C5 3 2 E5 5 4 | D5 1 1 C5 2 1 A4 3 5 | Bb4 0 3 D5 3 2 F5 5 4 | E5 1 1 D5 2 1 Bb4 3 5 | A4 0 2 G4 2 1 A4 3 2 C5 5 1 E5 6 2 | Eb5 0 3 C5 3 2 A4 5 1 F#4 6 2 | G4 0 1 A4 1 1 Bb4 2 1 D5 3 2 E5 5 1 G5 6 2 | F5 0 6",
       "B": "D5 0 3 F5 3 1 A5 4 4 | G5 0 2 F5 2 1 Db5 3 5 | C5 0 3 E5 3 1 G5 4 4 | F#5 0 2 Eb5 2 1 C5 3 5 | Bb4 0 3 D5 3 1 F5 4 4 | E5 0 2 D5 2 1 B4 3 5 | Bb4 0 1 C5 1 1 D5 2 1 F5 3 3 A5 6 2 | G5 0 4 E5 4 1 C5 5 3"}
CLAVE = (0, 3, 6, 10, 13)                              # Of 16 eighths, for the rim and the guitar
def tune():
    """(eighth, instrument, note, volume, left to right -1 to 1, how many eighths, or 0 to the end of the sample)"""
    out = []; at = 0
    for n, part in enumerate("AZBZ"):
        lead = "flute" if part == "B" else "vibes"; air = AIR[part].split("|")
        for b, chord in enumerate(HARMONY[part].split()):
            two = chord.split(","); half = b % 2 * 8
            for h, c in enumerate(two):
                root, tones, high = (q.split() for q in CHORDS[c]); o = h * 4
                for e, q, v in ((0, 0, .8), (3, 1, .5), (4, 1, .72), (7, 0, .5)):
                    if len(two) == 1 or e < 4: out.append((at + o + e, "bass", note(root[q]), v, 0, 0))
                for e in range(8 if len(two) == 1 else 4):
                    if (half + o + e) % 16 in CLAVE: [out.append((at + o + e, "guitar", note(q), .3 + .05 * (e == 0), -.45, 3)) for q in tones]
                for q, p in zip(high, (-.6, .6)): out.append((at + o, "pad", note(q) - 12, .1 + .03 * (part == "B"), p, 8 // len(two)))
            for e in range(8):
                out.append((at + e, "shaker", 60, (.2, .1)[e % 2] + .07 * (e % 4 == 2), .5, 0))
                if (half + e) % 16 in CLAVE: out.append((at + e, "rim", 60, .2, .25, 0))
                if e in (0, 3, 4, 7): out.append((at + e, "kick", 60, .34 if e in (0, 4) else .2, 0, 0))
                if part == "B" and e in (2, 6): out.append((at + e, "brush", 60, .16, -.2, 0))
            q = air[b].split()
            for i in range(0, len(q), 3): out.append((at + int(q[i + 1]), lead, note(q[i]), .5 if lead == "vibes" else .34, .12, int(q[i + 2]) + (1 if lead == "vibes" else 0)))
            at += BAR
    return sorted(out, key=lambda q: q[0]), at

# ---- The effects ---------------------------------------------------------------------------------------
def noise(t): return g.standard_normal(len(t))
def tone(t, f0, f1, k): return np.sin(2 * np.pi * (f1 * t + (f0 - f1) / k * (1 - np.exp(-k * t))))                   # Slides from f0 to f1
def shot(s, k, dark, thump): t = t_(s); x = noise(t); return np.tanh(2.2 * (low(x, dark) * 2.2 * np.exp(-k * t) + .9 * tone(t, thump * 3, thump, 40) * np.exp(-k * .7 * t))) * np.minimum(1, t / .0008)
def rifle(): return shot(.28, 26, 3600, 90)
def scatter(): return shot(.55, 11, 2300, 62)
def repeater(): return shot(.16, 44, 4800, 130)
def pistol(): return shot(.3, 24, 5200, 150)
def flamer(): t = t_(.3); return low(noise(t), 1300) * np.minimum(1, t / .05) * np.minimum(1, (.3 - t) / .12)
def rocket(): t = t_(.8); x = noise(t); return (low(x, 900) * 2 + .3 * (x - low(x, 3000))) * np.minimum(1, t / .03) * np.exp(-4 * t) + .5 * tone(t, 220, 60, 6) * np.exp(-7 * t)
def blast(): t = t_(1.6); return np.tanh(3 * (low(noise(t), 700) * 3 * np.exp(-3.4 * t) + tone(t, 110, 32, 9) * np.exp(-3 * t)))
def swing(): t = t_(.22); x = noise(t); return (low(x, 2600) - low(x, 600)) * np.sin(np.pi * t / .22) ** 2
def dart(): t = t_(.18); x = noise(t); return .7 * (x - low(x, 2500)) * np.exp(-45 * t) + .8 * tone(t, 1500, 420, 26) * np.exp(-24 * t)
def pop(): t = t_(.3); return tone(t, 260, 1050, 60) * np.exp(-26 * t) + .7 * noise(t) * np.exp(-120 * t) + .5 * low(noise(t), 1500) * np.exp(-18 * t)       # A cork, and what was behind it
def swell(): t = t_(1.1); f = 210 + 420 * (t / 1.1) ** 1.6 + 26 * np.sin(2 * np.pi * 9 * t); return (np.sin(p := 2 * np.pi * np.cumsum(f) / RATE) + .4 * np.sin(2 * p) + .3 * low(noise(t), 1800)) * np.minimum(1, t / .08) * np.minimum(1, (1.1 - t) / .02)  # Rubber, stretched
def pfft(): t = t_(.6); f = 175 - 90 * t + 16 * np.sin(2 * np.pi * 27 * t); s = (np.cumsum(f) / RATE) % 1; x = low(np.where(s < .3, 1.0, -.43), 2200); return (x + .35 * noise(t)) * np.minimum(1, t / .01) * np.minimum(1, (.6 - t) / .2)              # Air through a small hole
def splash(): t = t_(.9); x = low(noise(t), 1500) - .6 * low(noise(t), 260); return x * np.minimum(1, t / .09) * np.exp(-5.5 * t) + .22 * np.sin(2 * np.pi * np.cumsum(420 + 260 * np.sin(2 * np.pi * 9 * t)) / RATE) * np.exp(-((t - .34) / .06) ** 2)              # An oar goes into still water
def toll():
    """One stroke of a large bell far off: its notes don't belong together, and the low ones last."""
    t = t_(3.4); x = sum(v * np.sin(2 * np.pi * 110 * k * t + .7 * i) * np.exp(-t / d) for i, (k, v, d) in enumerate(((.5, .8, 2.2), (1, 1, 1.5), (1.003, .5, 1.6), (1.19, .7, 1.0), (1.5, .35, .7), (2, .6, .6), (2.52, .3, .35), (3.01, .25, .25), (4.1, .2, .13), (5.4, .12, .07))))
    return x / 3 * np.minimum(1, t / .004) * np.minimum(1, (3.4 - t) / .5)
def take(): t = t_(.5); return sum(np.where(t >= d, np.sin(2 * np.pi * hz(m) * (t - d)) * np.exp(-11 * np.maximum(0, t - d)), 0) for m, d in ((77, 0), (81, .06), (84, .12)))
def ouch(): t = t_(.26); f = 190 * np.exp(-3 * t); s = (np.cumsum(f) / RATE) % 1; return low(2 * s - 1, 900) * np.minimum(1, t / .01) * np.exp(-9 * t) + .5 * low(noise(t), 1200) * np.exp(-40 * t)
def groan():
    """A voice with nobody in it: a buzz through three hollows that move from o to a."""
    t = t_(1.2); f = 88 - 22 * t + 5 * np.sin(2 * np.pi * 3.1 * t) + low(noise(t), 12) * 30; p = 2 * np.pi * np.cumsum(f) / RATE; k = np.clip(t / .7, 0, 1); x = np.zeros(len(t))
    for h in range(1, 34): q = h * f; x += np.sin(h * p) / h ** .3 * sum(a * np.exp(-((q - (u + (v - u) * k)) / w) ** 2) for u, v, w, a in ((420, 640, 90, 1), (820, 1080, 120, .6), (2300, 2400, 200, .22)))
    return (x + .06 * low(noise(t), 1500)) * np.minimum(1, t / .15) * np.minimum(1, (1.2 - t) / .45)
def bark(): t = t_(.3); f = 330 * np.exp(-5 * t); s = (np.cumsum(f) / RATE) % 1; return np.tanh(2 * (low(2 * s - 1, 1500) + .5 * low(noise(t), 2400))) * np.minimum(1, t / .012) * np.exp(-13 * t)
def stomp(): t = t_(.8); return np.tanh(2.5 * (tone(t, 120, 36, 20) * np.exp(-6 * t) + low(noise(t), 420) * 2 * np.exp(-11 * t)))
def ding(): t = t_(1.6); return sum(a * np.sin(2 * np.pi * 1318.5 * r * t) * np.exp(-d * t) for r, a, d in ((1, 1, 3), (2.76, .3, 7), (5.4, .1, 16)))
def clank(): t = t_(.5); return sum(np.sin(2 * np.pi * f * t) * np.exp(-d * t) for f, d in ((310, 9), (487, 12), (811, 15), (1290, 22), (2170, 30))) + noise(t) * np.exp(-90 * t)
def quack(): t = t_(.24); f = 300 - 330 * t; s = (np.cumsum(f) / RATE) % 1; x = np.where(s < .22, 1.0, -.28); return (low(x, 2600) - low(x, 700)) * (1 + .5 * np.sin(2 * np.pi * 31 * t)) * np.minimum(1, t / .008) * np.minimum(1, (.24 - t) / .07)       # Through the nose
def buzz(): t = t_(.7); s = (120 * t) % 1; x = np.tanh(3 * low(2 * s - 1, 3200)); return (x + .4 * noise(t) * (np.sin(2 * np.pi * 60 * t) > .6)) * np.minimum(1, t / .004) * np.minimum(1, (.7 - t) / .3)                                             # The X-ray
#          how, how much of the room, how loud
def horn():
    """Of a lorry: two notes that don't go together."""
    t = t_(1.1); x = sum(np.tanh(3 * np.sin(2 * np.pi * f * t + .3 * np.sin(2 * np.pi * 5 * t))) for f in (233, 277, 349)); return low(x, 1700) * np.minimum(1, t / .03) * np.minimum(1, (1.1 - t) / .12)
def beep(): t = t_(.3); return (np.sin(2 * np.pi * 1180 * t) + .3 * np.sin(2 * np.pi * 2360 * t)) * np.minimum(1, t / .008) * np.minimum(1, (.3 - t) / .03)
ROAD = {"horn": (horn, .2, .5), "beep": (beep, .12, .3)}                     # Only in the game: the recordings stay as they are
EFFECTS = {"rifle": (rifle, .1, .34), "scatter": (scatter, .14, .55), "repeater": (repeater, .08, .27), "pistol": (pistol, .12, .4), "flamer": (flamer, .05, .34), "rocket": (rocket, .12, .5), "blast": (blast, .16, .8), "swing": (swing, 0, .4),
           "dart": (dart, .08, .3), "pop": (pop, .15, .75), "swell": (swell, .05, .22), "pfft": (pfft, .08, .5), "take": (take, .15, .4), "splash": (splash, .2, .3), "toll": (toll, .0, .8), "ouch": (ouch, .1, .5), "groan": (groan, .25, .3), "bark": (bark, .15, .36), "stomp": (stomp, .16, .85), "ding": (ding, .2, .45), "clank": (clank, .2, .4), "quack": (quack, .12, .5), "buzz": (buzz, .15, .3)}

# ---- What they say: in the game only, not in the recordings ----------------------------------------------
VOWEL = {"a": (730, 1090, 2440), "o": (570, 840, 2410), "u": (300, 870, 2240), "e": (530, 1840, 2480), "m": (250, 1100, 2200)}
def curve(t, *points): return np.interp(t, *zip(*points))
def voice(s, pitch, vowels, loud, air=.06, rough=0.0):
    """A throat: a buzz through three hollows. pitch, vowels and loud are (seconds, what) points; rough is for a throat that isn't well."""
    t = t_(s); f = curve(t, *pitch) * (1 + .02 * np.sin(2 * np.pi * 5.3 * t)) + low(noise(t), 14) * 40; p = 2 * np.pi * np.cumsum(f) / RATE; x = np.zeros(len(t))
    hollow = [curve(t, *[(at, VOWEL[v][k]) for at, v in vowels]) for k in range(3)]
    for h in range(1, int(3600 / f.min())): q = h * f; x += np.sin(h * p) / h ** .3 * sum(a * np.exp(-((q - c) / w) ** 2) for c, w, a in zip(hollow, (95, 130, 210), (1, .6, .25))) * (q < 5000)
    return (x * (1 - rough * (.5 + .5 * np.sin(p / 2 + 3 * low(noise(t), 60)))) + air * low(noise(t), 1800)) * curve(t, *loud)
def moan(): return voice(1.4, ((0, 200), (.4, 238), (1.4, 160)), ((0, "m"), (.35, "o"), (.8, "a"), (1.4, "o")), ((0, 0), (.25, .8), (.8, 1), (1.4, 0)))
def moan2(): return voice(1.1, ((0, 255), (.5, 205), (1.1, 225)), ((0, "u"), (.5, "e"), (1.1, "m")), ((0, 0), (.15, 1), (.7, .8), (1.1, 0)), .1, .3)
def moan3(): return voice(1.6, ((0, 88), (.6, 112), (1.6, 72)), ((0, "u"), (.6, "a"), (1.6, "o")), ((0, 0), (.3, .8), (.9, 1), (1.6, 0)), .08, .5)
def hurt(): return voice(.34, ((0, 210), (.06, 300), (.34, 170)), ((0, "a"), (.34, "e")), ((0, 0), (.02, 1), (.34, 0)), .3, .5)
def cry(): return voice(.9, ((0, 260), (.12, 350), (.9, 120)), ((0, "a"), (.5, "o"), (.9, "u")), ((0, 0), (.03, 1), (.4, .8), (.9, 0)), .2, .5)
def cry2(): return voice(1.0, ((0, 130), (.12, 185), (1.0, 58)), ((0, "a"), (.6, "o"), (1.0, "u")), ((0, 0), (.03, 1), (.4, .8), (1.0, 0)), .2, .7)
def mask():
    """In, a click of the valve, and out, longer and lower."""
    t = t_(1.7); x = noise(t); a = curve(t, (0, 0), (.3, 1), (.62, 0), (1.7, 0)); b = curve(t, (0, 0), (.75, 0), (.95, 1), (1.7, 0))
    return (low(x, 2300) - low(x, 900)) * a + 1.5 * (low(x, 900) - low(x, 300)) * b + .25 * np.where(t > .68, np.sin(2 * np.pi * 900 * t) * np.exp(-120 * np.maximum(0, t - .68)), 0)
def syllables(n, each, base, r): return [(i * each, base * r.uniform(.85, 1.25)) for i in range(n + 1)], [(k * each / 2, "ua"[k % 2] if k % 3 else "o") for k in range(2 * n + 1)], [(k * each / 2, (.12, 1)[k % 2]) for k in range(2 * n + 1)]
def mumble():
    """Business: every word of it is wah."""
    return voice(1.5, *syllables(7, .214, 128, np.random.default_rng(11)), .04)
def radio():
    """A man in black, by radio: the same in a narrow band, and a beep that ends it."""
    x = voice(1.3, *syllables(8, .1625, 105, np.random.default_rng(12)), .1); x = np.tanh(5 * norm(low(x, 2600) - low(x, 700))); t = t_(.22); y = (x + .1 * noise(x)) * .6
    return np.concatenate((y, .5 * np.sin(2 * np.pi * 1650 * t) * np.minimum(1, t / .005)))
def growl(): t = t_(1.1); f = 64 + 10 * np.sin(2 * np.pi * 2.1 * t); s = (np.cumsum(f) / RATE) % 1; return np.tanh(2.5 * (low(2 * s - 1, 700) + .7 * low(noise(t), 900))) * (.55 + .45 * np.sin(2 * np.pi * 27 * t)) * curve(t, (0, 0), (.2, 1), (.8, .8), (1.1, 0))
def yelp(): t = t_(.3); f = curve(t, (0, 420), (.07, 980), (.3, 380)); p = 2 * np.pi * np.cumsum(f) / RATE; return (np.sin(p) + .5 * np.sin(2 * p) + .25 * np.sin(3 * p)) * curve(t, (0, 0), (.015, 1), (.3, 0))
def squeak():
    """Two of them, the second higher, through teeth."""
    t = t_(.24); f = curve(t, (0, 1900), (.04, 2900), (.09, 2300), (.11, 2500), (.16, 3600), (.24, 2400)); p = 2 * np.pi * np.cumsum(f * (1 + .03 * np.sin(2 * np.pi * 55 * t))) / RATE; return (np.sin(p) + .4 * np.sin(2 * p) + .12 * noise(t)) * curve(t, (0, 0), (.01, 1), (.08, .5), (.10, .05), (.125, .9), (.24, 0))
def roar(): return np.tanh(2.4 * norm(voice(1.9, ((0, 62), (.4, 92), (1.9, 44)), ((0, "o"), (.5, "a"), (1.9, "o")), ((0, 0), (.15, 1), (1.1, .9), (1.9, 0)), .7, .8)))
def flush():
    """Water that turns, faster and lower, and what the pipe says at the end."""
    t = t_(2.2); x = noise(t); y = (low(x, 2600) - low(x, 500)) * curve(t, (0, 0), (.08, 1), (1.2, .8), (1.7, .15), (2.2, 0)); y *= 1 + .5 * np.sin(2 * np.pi * np.cumsum(curve(t, (0, 5), (1.7, 17), (2.2, 9))) / RATE)
    return y + .8 * np.sin(2 * np.pi * np.cumsum(curve(t, (0, 90), (1.4, 90), (1.8, 190), (2.2, 70))) / RATE) * curve(t, (0, 0), (1.4, 0), (1.6, .5), (1.8, .9), (2.2, 0)) * (np.sin(2 * np.pi * 11 * t) > 0)
def chime():
    """Before an announcement: three soft notes, down."""
    t = t_(2.0); return sum(np.where(t >= d, (np.sin(p := 2 * np.pi * hz(m) * (t - d)) + .3 * np.sin(2 * p) + .12 * np.sin(4 * p)) * np.exp(-3.2 * np.maximum(0, t - d)), 0) for m, d in ((76, 0), (72, .38), (67, .76)))
VOICES = {"moan": (moan, .22, .26), "moan2": (moan2, .22, .24), "moan3": (moan3, .22, .3), "hurt": (hurt, .12, .32), "cry": (cry, .2, .36), "cry2": (cry2, .2, .4), "mask": (mask, .1, .26), "mumble": (mumble, .15, .27), "radio": (radio, .06, .2),
          "growl": (growl, .12, .32), "yelp": (yelp, .15, .3), "squeak": (squeak, .12, .2), "roar": (roar, .25, .6), "flush": (flush, .3, .4),
          "chime": (chime, .3, .34)}
CHATTER = ("moan", "moan2", "moan3", "mask", "mumble", "radio", "growl")          # Never cuts anything off

# ---- What scene.bin gets -------------------------------------------------------------------------------
PARTS = {"bass": 0, "guitar": 1, "pad": 2, "vibes": 3, "flute": 3, "shaker": 4, "kick": 5, "rim": 6, "brush": 7}
LOUD = 27000                                            # Of 32768, as recorded: some room for much at once
def wind():
    """A loop: what blows round the walkway, and the rain. At half of RATE, for there is little above it."""
    r = np.random.default_rng(21); n = int(5.2 * RATE / 2); f = np.fft.rfftfreq(n, 2 / RATE); k = lambda: np.fft.rfft(r.standard_normal(n)); t = np.arange(n) / n * 2 * np.pi      # All of whole periods: it has no seam
    band = lambda f0, w: np.fft.irfft(k() * np.exp(-((f - f0) / w) ** 2), n); one = lambda x: x / x.std()
    gust = .55 + .3 * np.sin(t + 1) + .15 * np.sin(3 * t); x = one(np.fft.irfft(k() / (1 + (f / 170) ** 2), n)) * gust + .34 * one(band(430, 46)) * gust ** 2 + .2 * one(band(640, 40)) * (.5 + .5 * np.sin(2 * t)) ** 2 + .07 * one(np.fft.irfft(k() * (f > 1800), n))
    return norm(x, .85)
def loud(v, pan): return round(v * min(1, 1 - pan) * LOUD) << 16 | round(v * min(1, 1 + pan) * LOUD)
def samples(x): return (np.clip(x, -1, 1) * 32767).round().astype("<i2").tobytes()
def moods(raw):
    """From (lethe, lyssa, rot, loudness) of each picture, 0 to 1."""
    for t, (lethe, lyssa, rot, vol) in enumerate(raw):
        bend = 2 ** ((lethe * (-2.2 + 1.5 * math.sin(t / 23) + .5 * math.sin(t / 9.1)) + rot * (.5 * math.sin(t / 37) - .5) + lyssa) / 12); speed = (1 - .34 * lethe) * (1 + .3 * lyssa) * (1 - .1 * rot)
        yield round(bend * 32768) << 16 | round(speed * 128) << 8 | min(15, round(vol * 16)) << 4 | (lyssa > .3) << 3 | round(rot * 7)
def image(put, words, raw, effects, more={}, first={}):
    """first, more: sounds before and after EFFECTS, for the game. Puts all of it into the scene with put(bytes) and returns where. effects: (picture, name, loudness, left to right)."""
    table, where = [], {}
    def add(name, m, x, loop): where.setdefault(name, []).append((m, len(table) // 4)); table.extend((put(samples(x)), len(x), 3 << 30 if loop else 0, round(65536 * RATE / FS)))
    for n, q in instruments().items(): [add(n, *k) for k in q]
    for n, (f, wet, _) in {**first, **EFFECTS, **more}.items(): x = f(); add("fx " + n, 60, norm(fade(room(x, wet, .4) if wet else x)), 0)
    assert where["boom"][0][1] == BOOM, "sw/greek_sound.h has the boom elsewhere"
    score, end = tune(); out = []
    for at, n, m, v, pan, long in score: base, i = min(where[n], key=lambda q: abs(q[0] - m)); out += [at << 16 | min(15, long) << 12 | PARTS[n] << 8 | i, round(65536 * RATE / FS * 2 ** ((m - base) / 12)), loud(v * .56, pan)]
    fx = []; busy = {14: (0, 0), 15: (0, 0)}; lost = 0                                         # Voice: until when, and how much what is there matters
    for at, n, v, pan in sorted(effects, key=lambda q: q[0]):
        _, i = where["fx " + n][0]; voice = 13; long = table[4 * i + 1] / RATE * PIC * .7; much = MATTERS.get(n, 1)
        if n not in GUNS:
            free = [k for k, (until, m) in busy.items() if until <= at or m < much or m == much and until - at < long * .6]
            if not free: lost += 1; continue
            voice = min(free, key=lambda k: (busy[k][0] > at, busy[k][1], busy[k][0])); busy[voice] = at + long, much
        r = (at * 40503 + len(fx) * 9973) % 1024 / 1024 - .5; fx += [at << 8 | i, voice << 28 | round(65536 * RATE / FS * 2 ** ((0 if n in ("ding", "take") else r * 3) / 12)), loud(min(1.0, v * EFFECTS[n][2]), max(-.8, min(.8, pan)))]         # Never twice quite the same
    print(f"sound: {len(fx) // 3} effects, {lost} more found no voice")
    return put(words([put(words(table)), put(words(out)), len(out) // 3, end, put(words(list(moods(raw)))), put(words(fx)), len(fx) // 3]))
GUNS = ("rifle", "scatter", "repeater", "flamer", "rocket", "swing")
MATTERS = {"toll": 3, "blast": 3, "horn": 3, "beep": 2, "pop": 3, "pfft": 3, "stomp": 3, "ding": 3, "clank": 3, "take": 2, "swell": 2, "ouch": 2, "chime": 3}        # All others 1
BOOM = 20                                               # The instrument that the kick becomes on Lyssa
