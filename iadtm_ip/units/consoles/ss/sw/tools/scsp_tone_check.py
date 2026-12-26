#!/usr/bin/env python3
# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
"""Saturn Gate 7 step 6: the pitch of the board's test tones (sw/snd/snd_tone.s) in a
bench log (ss_scu_sys_tb +PCMLOG: "O <left> <right>" a sample).

The log is cut into notes where the output is silent for at least GAP samples. Each
note's pitch is counted from its rising zero crossings over its middle half (where the
envelope holds), at 44,100 samples a second, and must be within TOL of the scale's next
note (C4 D4 E4 F4 G4 A4 B4 C5, equal temperament from A4 = 440 Hz); left and right must be
equal (the scale is in the middle). Notes past the scale are not checked.

    scsp_tone_check.py <log> [--notes N]
"""
import argparse
import sys

FS = 44100.0
GAP = 1000
TOL = 0.002
SCALE = [("C4", 261.626), ("D4", 293.665), ("E4", 329.628), ("F4", 349.228),
         ("G4", 391.995), ("A4", 440.0), ("B4", 493.883), ("C5", 523.251)]


def s16(h):
    v = int(h, 16)
    return v - 65536 if v & 0x8000 else v


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("log")
    p.add_argument("--notes", type=int, default=len(SCALE), help="notes that must be there")
    a = p.parse_args()

    left, right = [], []
    with open(a.log) as f:
        for line in f:
            if line.startswith("O "):
                _, l, r = line.split()
                left.append(s16(l))
                right.append(s16(r))

    # the notes: runs of sound between silences of GAP samples or more
    notes, start, quiet = [], None, 0
    for i, v in enumerate(left):
        if v != 0 or right[i] != 0:
            if start is None:
                start = i
            quiet = 0
        elif start is not None:
            quiet += 1
            if quiet >= GAP:
                notes.append((start, i - quiet + 1))
                start, quiet = None, 0
    if start is not None:
        notes.append((start, len(left) - quiet))

    bad = 0
    for k, (b, e) in enumerate(notes[:len(SCALE)]):
        name, want = SCALE[k]
        m0, m1 = b + (e - b) // 4, e - (e - b) // 4
        ups = [i for i in range(m0 + 1, m1) if left[i - 1] < 0 <= left[i]]
        hz = (len(ups) - 1) * FS / (ups[-1] - ups[0]) if len(ups) > 2 else 0.0
        lr = sum(1 for i in range(b, e) if left[i] != right[i])
        ok = abs(hz / want - 1.0) <= TOL and lr == 0
        bad += not ok
        print(f"scsp_tone_check: {name} {e - b} samples, {hz:.2f} Hz (want {want:.2f}), "
              f"peak {max(abs(v) for v in left[b:e])}, left/right differ in {lr}"
              f"{'' if ok else '  WRONG'}")
    if len(notes) < a.notes:
        print(f"scsp_tone_check: {len(notes)} notes, want {a.notes}")
        bad += 1
    print(f"scsp_tone_check: {min(len(notes), len(SCALE))} notes checked, {bad} wrong")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
