#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model and test scenarios for ng_snd_mix, the sound mix (self-written).

Writes, into the output directory:
  ng_snd_mix_stim.hex    one line per master clock with an event, 37 hex digits:
                         DDDD (clocks since the previous event, at least 1), F (bit 1
                         an FM tick, bit 0 an SSG tick), SSSS (SSG), AAAAA aaaaa
                         (ADPCM-A left, right, 19 bits), BBBB bbbb (ADPCM-B left,
                         right), FFFFF fffff (FM left, right, 18 bits); the source
                         values apply from that clock on
  ng_snd_mix_expect.hex  per FM tick: left (4 hex digits), right (4)

The model follows hdl/ng_snd_mix.sv's header with its own code: the SSG window ends
with the FM tick and takes a tick in that clock, sums saturate at 2^24 - 1; FM and the
SSG are taken from 3 FM ticks before, ADPCM-B from 1 before and ADPCM-A from this one;
the chip's clamp to 16 bits and then the SSG and the second clamp.

usage: ng_snd_mix_gen.py <output directory>
"""
import os
import random
import sys

SSG_PERIOD = 12          # Master clocks per SSG tick in ng (4 YM2610 clocks of 3)
FM_PERIOD = 432          # Master clocks per FM sample (144 YM2610 clocks)


def clamp16(v):
    return max(-32768, min(32767, v))


def mix_side(fm, a, b, s):
    chip = clamp16(fm + (a >> 1) + (b >> 1))   # Python >> on ints is arithmetic
    return clamp16(chip + ((s * 4161) >> 17))


class Mix:
    def __init__(self):
        self.acc = 0
        self.past = [(0, 0, 0, 0, 0)] * 3          # fl, fr, s, bl, br, oldest first

    def clock(self, ssg_tick, fm_tick, ssg, al, ar, bl, br, fl, fr):
        s = self.acc + (ssg if ssg_tick else 0)
        s = min(s, (1 << 24) - 1)
        if fm_tick:
            self.acc = 0
            f3l, f3r, s3, _, _ = self.past[0]
            b1l, b1r = self.past[-1][3:]
            self.past = self.past[1:] + [(fl, fr, s, bl, br)]
            return mix_side(f3l, al, b1l, s3), mix_side(f3r, ar, b1r, s3)
        self.acc = s
        return None


def scenarios(rng):
    """Yield (clock, ssg_tick, fm_tick, values) events in clock order; values is a
    dict of the sources that change at that clock."""
    events = []
    clk = 4

    def real(n_samples, ssg_phase, pick):
        """ng's own timing: an SSG tick every 12 clocks, an FM tick every 432, the
        FM tick ssg_phase clocks after an SSG tick (0: in the same clock)."""
        nonlocal clk
        base = clk + SSG_PERIOD
        for k in range(n_samples):
            t0 = base + k * FM_PERIOD
            for j in range(36):
                t = t0 + j * SSG_PERIOD
                events.append((t, True, False, {"ssg": pick("ssg")}))
            tf = t0 + 35 * SSG_PERIOD + ssg_phase
            v = {n: pick(n) for n in ("al", "ar", "bl", "br", "fl", "fr")}
            v_tick = (tf, ssg_phase == 0, True, v)
            if ssg_phase == 0:
                events.pop()             # merge with the SSG tick in that clock
                v["ssg"] = pick("ssg")
            events.append(v_tick)
        clk = base + n_samples * FM_PERIOD + SSG_PERIOD

    def realistic(name):
        # Ranges the blocks give: ng_ssg 3 x 8191, ng_adpcma 6 x 32768,
        # ng_adpcmb 16 bits, ng_fm 4 x 16380.
        if name == "ssg":
            return rng.choice([0, 8191, 2 * 8191, 3 * 8191, rng.randrange(0, 24574)])
        if name in ("al", "ar"):
            return rng.randrange(-6 * 32768, 6 * 32768)
        if name in ("bl", "br"):
            return rng.randrange(-32768, 32768)
        return rng.randrange(-4 * 16380, 4 * 16380 + 1)

    def small(name):
        if name == "ssg":
            return rng.randrange(0, 4000)
        if name in ("al", "ar"):
            return rng.randrange(-12000, 12000)
        if name in ("bl", "br"):
            return rng.randrange(-8000, 8000)
        return rng.randrange(-8000, 8000)

    def full(name):
        if name == "ssg":
            return rng.randrange(0, 1 << 16)
        if name in ("al", "ar"):
            return rng.randrange(-(1 << 18), 1 << 18)
        if name in ("bl", "br"):
            return rng.randrange(-(1 << 15), 1 << 15)
        return rng.randrange(-(1 << 17), 1 << 17)

    zero = lambda name: 0

    # 1. Silence, then each source alone at ng's timing.
    real(20, 5, zero)
    for only in ("ssg", "al", "ar", "bl", "br", "fl", "fr"):
        real(40, 5, lambda n, o=only: realistic(n) if n == o else 0)

    # 2. Both phases of ng's timing, mostly inside the 16-bit range, then the
    #    blocks' full ranges (the clamps act often).
    real(1500, 5, small)
    real(1500, 0, small)
    real(1500, 7, realistic)
    real(1500, 0, realistic)

    # 3. Clamps: the chip's sum past each limit, the SSG then past +32767, and a
    #    clamped negative sum brought back by the SSG.
    def fixed(vals):
        return lambda n: vals.get(n, 0)
    for vals in ({"fl": 131071, "fr": -131072},
                 {"al": 262143, "ar": -262144},
                 {"bl": 32767, "br": -32768},
                 {"fl": 32767, "fr": -32768, "ssg": 24573},
                 {"fl": 30000, "fr": -32768, "al": 4000, "ar": -100000, "ssg": 24573},
                 {"fl": 100000, "fr": -100000, "ssg": 65535},
                 {"fl": -1, "fr": 1, "al": -1, "ar": 1, "bl": -1, "br": 1},
                 {"al": -3, "ar": 3, "bl": -3, "br": 3}):
        real(10, 5, fixed(vals))

    # 4. Irregular windows: 0 to 80 SSG ticks at random gaps, the FM tick sometimes
    #    in the same clock as the last, sometimes with no SSG tick at all.
    for _ in range(1500):
        n = rng.choice([0, 1, 2, 35, 36, 37, rng.randrange(0, 81)])
        for _ in range(n):
            clk += rng.randrange(1, 20)
            events.append((clk, True, False, {"ssg": full("ssg")}))
        v = {n2: full(n2) for n2 in ("al", "ar", "bl", "br", "fl", "fr")}
        if n and rng.random() < 0.3:
            t, _, _, sv = events.pop()
            v.update(sv)
            events.append((t, True, True, v))
        else:
            clk += rng.randrange(1, 20)
            events.append((clk, False, True, v))
        clk += 1

    # 5. A window long enough to saturate the sum (700 x 65535 > 2^24 - 1), then
    #    a normal one: the accumulator restarts from 0.
    for _ in range(700):
        clk += 1
        events.append((clk, True, False, {"ssg": 65535}))
    clk += 1
    events.append((clk, False, True, {n: 0 for n in ("al", "ar", "bl", "br", "fl", "fr")}))
    real(10, 5, realistic)

    # 6. Silence at the end.
    real(10, 5, zero)
    return events


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    rng = random.Random(0x4E47_4D49)
    events = scenarios(rng)

    m = Mix()
    cur = {n: 0 for n in ("ssg", "al", "ar", "bl", "br", "fl", "fr")}
    stim, expect = [], []
    prev = 0
    for t, st, ft, v in events:
        assert t > prev and t - prev < 1 << 16, (t, prev)
        cur.update(v)
        r = m.clock(st, ft, cur["ssg"], cur["al"], cur["ar"], cur["bl"], cur["br"],
                    cur["fl"], cur["fr"])
        if r is not None:
            expect.append(r)
        stim.append(f"{t - prev:04x}{(int(ft) << 1) | int(st):01x}{cur['ssg']:04x}"
                    f"{cur['al'] & 0x7FFFF:05x}{cur['ar'] & 0x7FFFF:05x}"
                    f"{cur['bl'] & 0xFFFF:04x}{cur['br'] & 0xFFFF:04x}"
                    f"{cur['fl'] & 0x3FFFF:05x}{cur['fr'] & 0x3FFFF:05x}")
        prev = t
    with open(os.path.join(d, "ng_snd_mix_stim.hex"), "w") as f:
        f.write("\n".join(stim) + "\n")
    with open(os.path.join(d, "ng_snd_mix_expect.hex"), "w") as f:
        f.write("\n".join(f"{l & 0xFFFF:04x}{r & 0xFFFF:04x}" for l, r in expect) + "\n")
    n_clamp = sum(1 for l, r in expect for x in (l, r) if x in (32767, -32768))
    print(f"{len(stim)} events, {len(expect)} samples, {n_clamp} sides at a limit")


if __name__ == "__main__":
    main()
