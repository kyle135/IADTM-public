#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model and test scenarios for ng_ssg, the YM2610's SSG (self-written).

Writes, into the output directory:
  ng_ssg_writes.hex  register writes, one per line: TTTTTTRRDD (hex) = SSG clock T,
                     register R, data D; each takes effect from SSG clock T
  ng_ssg_expect.hex  the expected output at every SSG clock, 4 hex digits a line
  ng_ssg_expect_env.hex  the envelope level at every SSG clock

The model follows the behavior in hdl/ng_ssg.sv's header, clock by clock, with its own
code: prescaler, tone, noise and envelope counters, the 17-bit LFSR, the 32-step
envelope with its four shape bits, the mixer and the 1.5 dB volume table.

usage: ng_ssg_gen.py <output directory>
"""
import os
import random
import sys

VOL = [0] + [round(8191 * 10 ** ((n - 31) * 1.5 / 20)) for n in range(1, 32)]


class Ssg:
    def __init__(self):
        self.reg = [0] * 14
        self.pre = 0
        self.tcnt = [0, 0, 0]
        self.tone = [0, 0, 0]
        self.ncnt = 0
        self.lfsr = 1
        self.ecnt = 0
        self.step = 0
        self.rise = False
        self.hold = False
        self.hold_lvl = 0
        self.env_restart = False

    def write(self, r, d):
        if r <= 13:
            self.reg[r] = d
        if r == 13:
            self.env_restart = True

    def period(self, lo, hi, mask_hi):
        p = (self.reg[hi] & mask_hi) << 8 | self.reg[lo]
        return p or 1

    def env_level(self):
        if self.hold:
            return self.hold_lvl
        return self.step if self.rise else 31 - self.step

    def clock(self):
        """One SSG clock; returns (output, envelope level)."""
        shape = self.reg[13]
        count8 = (self.pre & 7) == 0
        count16 = self.pre == 0
        self.pre = (self.pre + 1) & 15
        if self.env_restart:
            self.env_restart = False
            self.step, self.rise, self.hold, self.ecnt = 0, bool(shape & 4), False, 0
            env_counts = False
        else:
            env_counts = True
        if count8:
            for i in range(3):
                tp = self.period(2 * i, 2 * i + 1, 0x0F)
                self.tcnt[i] += 1
                if self.tcnt[i] >= tp:
                    self.tcnt[i] = 0
                    self.tone[i] ^= 1
            if env_counts:
                self.ecnt += 1
                if self.ecnt >= self.period(11, 12, 0xFF):
                    self.ecnt = 0
                    if not self.hold:
                        if self.step != 31:
                            self.step += 1
                        elif not shape & 8:
                            self.hold, self.hold_lvl = True, 0
                        elif shape & 1:
                            self.hold = True
                            self.hold_lvl = 31 if bool(shape & 4) != bool(shape & 2) else 0
                        else:
                            self.step = 0
                            if shape & 2:
                                self.rise = not self.rise
        if count16:
            self.ncnt += 1
            if self.ncnt >= ((self.reg[6] & 0x1F) or 1):
                self.ncnt = 0
                bit = (self.lfsr ^ (self.lfsr >> 3)) & 1
                self.lfsr = (self.lfsr >> 1) | (bit << 16)
        env = self.env_level()
        out = 0
        for i in range(3):
            on = (self.tone[i] or self.reg[7] >> i & 1) and \
                 ((self.lfsr & 1) or self.reg[7] >> (i + 3) & 1)
            amp = self.reg[8 + i]
            lvl = env if amp & 0x10 else (0 if (amp & 15) == 0 else (amp & 15) * 2 + 1)
            if on:
                out += VOL[lvl]
        return out, env


def scenarios():
    """(clock, register, data) writes, in time order."""
    w = []
    t = 0

    def at(r, d):
        w.append((t, r, d))

    # Tones alone, each channel, several periods and every fixed level.
    for ch, tps in ((0, (1, 2, 3, 100)), (1, (0, 7, 255, 4095)), (2, (16, 300, 1000, 2))):
        at(7, 0x3F & ~(1 << ch))                # this tone only
        for tp in tps:
            at(2 * ch, tp & 0xFF)
            at(2 * ch + 1, tp >> 8)
            for lvl in range(16):
                at(8 + ch, lvl)
                t += 600
    at(8, 0); at(9, 0); at(10, 0)
    # Noise alone and with tones, several periods.
    for np_ in (0, 1, 5, 31):
        at(6, np_)
        at(7, 0x38 & ~0x08)                     # noise on A, all tones off
        at(8, 15)
        t += 3000
        at(7, 0x00)                             # everything on
        at(9, 12); at(10, 9)
        t += 3000
    # Every envelope shape, on all three channels, with a short period.
    at(7, 0x38)                                 # tones only
    for ep in (1, 3):
        at(11, ep); at(12, 0)
        for shape in range(16):
            at(8, 0x10); at(9, 0x10); at(10, 0x1A)
            at(13, shape)
            t += 8 * ep * 32 * 3 + 500          # three cycles and some
    # A long envelope period, and a restart mid-cycle.
    at(11, 0x00); at(12, 0x01)                  # 256
    at(13, 0x0E)
    t += 30000
    at(13, 0x0A)
    t += 20000
    # Period changes while counting, and a mixer sweep.
    at(0, 0x50); at(1, 0x00); at(8, 15)
    for k in range(40):
        at(0, random.randrange(256)); at(1, random.randrange(16))
        at(7, random.randrange(64))
        at(6, random.randrange(32))
        t += random.randrange(50, 900)
    t += 1000
    return w, t


def main():
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    random.seed(0x4E470008)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    writes, total = scenarios()
    m = Ssg()
    out, env = [], []
    k = 0
    for clk in range(total):
        while k < len(writes) and writes[k][0] == clk:
            m.write(writes[k][1], writes[k][2])
            k += 1
        o, e = m.clock()
        out.append(o)
        env.append(e)
    with open(os.path.join(d, "ng_ssg_writes.hex"), "w") as f:
        f.write("\n".join(f"{c:06x}{r:02x}{v:02x}" for c, r, v in writes) + "\n")
    with open(os.path.join(d, "ng_ssg_expect.hex"), "w") as f:
        f.write("\n".join(f"{o:04x}" for o in out) + "\n")
    with open(os.path.join(d, "ng_ssg_expect_env.hex"), "w") as f:
        f.write("\n".join(f"{e:02x}" for e in env) + "\n")
    print(f"{len(writes)} writes, {total} SSG clocks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
