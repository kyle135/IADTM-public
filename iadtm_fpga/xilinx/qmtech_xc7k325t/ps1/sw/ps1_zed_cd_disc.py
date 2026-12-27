#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The CD demo's disc (sw/ps1_zed_cd.S): write it as BIN and CUE, or check a simulation.

  ps1_zed_cd_disc.py make PREFIX            PREFIX.bin, PREFIX.cue
  ps1_zed_cd_disc.py check FRAME.ppm AUDIO.txt   the picture and the tune came out right

Track 1 (data, mode 2 form 1): sectors 0-15 empty, then from sector 16 a 320 x 240 picture
at 15 bits a pixel (75 sectors), a compact disc on a shaded background. Track 2 (audio,
two-second pregap): a short tune, 16 bits stereo at 44.1 kHz.
"""
import math
import struct
import sys

FRAME, PICTURE_AT, PREGAP = 2352, 16, 150
RATE = 44100
STEP = RATE // 5                                  # samples a note
TUNE = [60, 64, 67, 72, 76, 72, 67, 64, 57, 60, 64, 69, 72, 69, 64, 60,
        53, 57, 60, 65, 69, 65, 60, 57, 55, 59, 62, 67, 71, 67, 62, 59] * 2 + [60, 64, 67, 72] * 2


def picture():
    """15-bit pixels, 5 bits each of red (low), green, blue."""
    pixels = []
    for y in range(240):
        for x in range(320):
            dx, dy = x - 160 + 0.5, y - 120 + 0.5
            r = math.hypot(dx, dy)
            if r > 105 or r < 14:                 # around the disc, and its hole
                rgb = (2, 3 + y // 40, 8 + y // 20)
            elif r < 36:                          # the clear hub
                rgb = (18, 19, 21) if r > 33 or r < 17 else (12, 13, 16)
            else:                                 # rainbow reflections, four spokes of them
                a = 2 * math.atan2(dy, dx)
                light = 0.35 + 0.65 * abs(math.cos(a)) ** 3
                hue = (r - 36) / 69 * 2 * math.pi + a
                rgb = tuple(int(31 * light * (0.6 + 0.4 * math.cos(hue - k * 2.094))) for k in range(3))
            pixels.append(rgb[0] | rgb[1] << 5 | rgb[2] << 10)
    return pixels


def tune():
    samples = []
    for i in range(len(TUNE) * STEP):
        n, k = divmod(i, STEP)
        t, fade = k / RATE, min(1.0, k / 200) * math.exp(-3.0 * k / STEP)
        f = 440 * 2 ** ((TUNE[n] - 69) / 12)
        bass = 440 * 2 ** ((TUNE[n - n % 8] - 81) / 12)
        tone = fade * (math.sin(2 * math.pi * f * t) + 0.3 * math.sin(4 * math.pi * f * t))
        low = 0.5 * math.sin(2 * math.pi * bass * i / RATE)
        pan = 0.5 + 0.3 * math.sin(2 * math.pi * n / 16)
        samples.append((int(9000 * (2 * pan * tone + low)), int(9000 * (2 * (1 - pan) * tone + low))))
    samples += [(0, 0)] * (-len(samples) % (FRAME // 4))
    return samples


def bcd(v):
    return v // 10 * 16 + v % 10


def make(prefix):
    data = bytes(PICTURE_AT * 2048) + struct.pack("<76800H", *picture())
    data += bytes(-len(data) % 2048)
    track1 = len(data) // 2048
    with open(prefix + ".bin", "wb") as out:
        for n in range(track1):
            f = n + 150
            head = bytes([bcd(f // 4500), bcd(f // 75 % 60), bcd(f % 75), 2])
            sub = bytes([0, 0, 8, 0]) * 2
            body = b"\0" + b"\xff" * 10 + b"\0" + head + sub + data[2048 * n:2048 * n + 2048]
            out.write(body + bytes(FRAME - len(body)))          # (no EDC or ECC)
        out.write(bytes(PREGAP * FRAME))
        out.write(b"".join(struct.pack("<hh", *s) for s in tune()))
    def at(n):
        return f"{n // 4500:02d}:{n // 75 % 60:02d}:{n % 75:02d}"
    with open(prefix + ".cue", "w", encoding="ascii") as cue:
        name = prefix.rsplit("/", 1)[-1] + ".bin"
        cue.write(f'FILE "{name}" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n'
                  f"  TRACK 02 AUDIO\n    INDEX 00 {at(track1)}\n    INDEX 01 {at(track1 + PREGAP)}\n")


def check(frame, audio):
    words = open(frame, encoding="ascii").read().split()
    got = list(map(int, words[4:]))
    want = []
    pixels = picture()
    for y in range(480):
        row = []
        for p in pixels[320 * (y // 2):320 * (y // 2) + 320]:
            row += [(p >> 1) & 15, (p >> 6) & 15, (p >> 11) & 15] * 2
        want += row
    bad = sum(a != b for a, b in zip(got, want)) + abs(len(got) - len(want))
    print(f"picture: {bad} of {len(want)} colour values differ")

    heard = [tuple(map(int, line.split())) for line in open(audio, encoding="ascii")]
    start = next((i for i, s in enumerate(heard) if s != (0, 0)), None)
    if start is None:
        sys.exit("FAIL: no sound")
    # CD volume 7FFFh, main volume 1000h (x 2 / 8000h): a quarter
    score = tune()
    lead = next(i for i, s in enumerate(score) if abs(s[0]) >= 8 or abs(s[1]) >= 8)
    best = None
    for shift in range(-8, 9):
        pairs = [(heard[start + k], score[lead + k + shift]) for k in range(1000) if lead + k + shift >= 0]
        off = sum(abs(h[c] - s[c] / 4) > 2 for h, s in pairs for c in (0, 1))
        best = min(best or (off, shift), (off, shift))
    count = min(len(heard) - start, len(score) - lead - best[1])
    off = sum(abs(heard[start + k][c] - score[lead + k + best[1]][c] / 4) > 2
              for k in range(max(0, -lead - best[1]), count) for c in (0, 1))
    print(f"tune: {off} of {2 * count} sample values differ")
    if bad or off or count < 4000:
        sys.exit("FAIL: the CD demo's output is not the disc's")
    print("PASS: the picture and the tune are the disc's")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "make":
        make(sys.argv[2])
    elif len(sys.argv) == 4 and sys.argv[1] == "check":
        check(sys.argv[2], sys.argv[3])
    else:
        sys.exit(__doc__)
