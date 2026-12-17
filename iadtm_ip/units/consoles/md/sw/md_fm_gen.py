#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model and test script for md_ym2612, the whole YM2612 (self-written).

Writes, into the output directory:
  md_fm_writes.hex  one port write per line, TTTTTTADD (hex): before sample T, port A
                    (A1-A0, 0-3) gets DD
  md_fm_expect.hex  per sample: left (5 hex digits, 17-bit two's complement), right (5),
                    and the timer flags {B, A} (1)

The operators are ng's model (ng/sw/ng_fm_gen.py); this file adds the YM2612's six
channels, address register, timers, DAC and output stage, following the headers of
hdl/md_fm.sv and hdl/md_ym2612.sv. `make fm_ref_check` compares it with ymfm.

usage: md_fm_gen.py <output directory> [seed]   (the seed varies the random parts)
"""
import os
import random
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../ng/sw"))
from ng_fm_gen import ALG, LFO_MAX, SLOT, Fm, Op, rnd_op  # noqa: E402


# ---------------------------------------------------------------------------------------
# Model
# ---------------------------------------------------------------------------------------
class Ym2612(Fm):
    CH = 6

    def __init__(self):
        super().__init__()
        n = self.CH
        self.opreg = [[[0] * 7 for _ in range(4)] for _ in range(n)]
        self.flo, self.fhi, self.fbalg = [0] * n, [0] * n, [0] * n
        self.pan = [0xC0] * n
        self.ops = [[Op() for _ in range(4)] for _ in range(n)]
        self.fb = [[0, 0] for _ in range(n)]
        self.fb_in = [0] * n
        self.adr = 0                                # bit 8: part II
        self.dac, self.dac_en = 0, 0                # 9-bit two's complement, $2B D7
        self.na, self.nb, self.r27 = 0, 0, 0
        self.cnt_a, self.cnt_b, self.pre_b = 0, 0, 0
        self.flags = 0

    # --- ports ---
    def port(self, a, d):
        if a in (0, 2):
            self.adr = (a >> 1) << 8 | d
            return
        part, r = self.adr >> 8, self.adr & 0xFF
        if r >= 0x30:
            self.reg_ch(part, r, d)
        elif part == 0 and a == 1:
            self.reg_global(r, d)

    def reg_global(self, r, d):
        if r == 0x22:
            self.lfo_en, self.lfo_rate = (d >> 3) & 1, d & 7
        elif r == 0x24:
            self.na = (self.na & 3) | d << 2
        elif r == 0x25:
            self.na = (self.na & 0x3FC) | (d & 3)
        elif r == 0x26:
            self.nb = d
        elif r == 0x27:
            if d & 1 and not self.r27 & 1:
                self.cnt_a = self.na
            if d & 2 and not self.r27 & 2:
                self.cnt_b = self.nb
            self.flags &= ~(d >> 4) & 3
            self.r27 = d
            self.mode = d >> 6
        elif r == 0x28 and d & 3 != 3:
            for i in range(4):
                self.ops[(d & 3) + 3 * (d >> 2 & 1)][i].kon = (d >> (4 + i)) & 1
        elif r == 0x2A:
            self.dac = (self.dac & 1) | (d ^ 0x80) << 1
        elif r == 0x2B:
            self.dac_en = d >> 7
        elif r == 0x2C:
            self.dac = (self.dac & 0x1FE) | (d >> 3 & 1)

    def reg_ch(self, part, r, d):
        off = r & 3
        if off == 3 or r > 0xB7:
            return
        k = part * 3 + off
        if r & 0xF0 == 0xA0:
            if r & 0x0C == 0x0C:
                self.lat_m = d & 0x3F
            elif r & 0x0C == 0x08:
                if part == 0:
                    self.mlo[off], self.mhi[off] = d, self.lat_m
            elif r & 0x04:
                self.lat = d & 0x3F
            else:
                self.flo[k], self.fhi[k] = d, self.lat
        elif r >= 0xB4:
            self.pan[k] = d
        elif r >= 0xB0:
            self.fbalg[k] = d & 0x3F
        else:
            self.opreg[k][SLOT.index((r >> 2) & 3)][(r >> 4) - 3] = d

    def block_freq(self, k, i):
        if k == 2 and self.mode != 0 and i != 3:
            m = (1, 2, 0)[i]
            return (self.mhi[m] << 8) | self.mlo[m]
        return (self.fhi[k] << 8) | self.flo[k]

    # --- one sample ---
    def timers(self):
        """One count of timer A, and of B every 16th; returns timer A's overflow."""
        over = False
        if self.r27 & 1:
            self.cnt_a += 1
            if self.cnt_a == 1024:
                self.cnt_a, over = self.na, True
                if self.r27 & 4:
                    self.flags |= 1
        self.pre_b = (self.pre_b + 1) & 15
        if self.pre_b == 0 and self.r27 & 2:
            self.cnt_b += 1
            if self.cnt_b == 256:
                self.cnt_b = self.nb
                if self.r27 & 8:
                    self.flags |= 2
        return over

    def lfo(self):
        if not self.lfo_en:
            self.lfo_cnt = 0
            return 0x3F, 0
        if self.lfo_cnt & 0xFF >= LFO_MAX[self.lfo_rate]:
            self.lfo_cnt = (((self.lfo_cnt >> 8) + 1) << 8 | 2) & 0x7FFF
        else:
            self.lfo_cnt += 1
        c = self.lfo_cnt
        am = (c >> 8 & 0x3F) ^ (0 if c & 0x4000 else 0x3F)
        pm = (c >> 10 & 7) ^ (7 if c & 0x2000 else 0)
        return am, -pm if c & 0x4000 else pm

    def sample(self):
        if self.timers() and self.mode == 2:
            for op in self.ops[2]:
                op.kcsm = 1
        self.eg_sub = (self.eg_sub + 1) % 3
        if self.eg_sub == 0:
            self.eg_cnt = (self.eg_cnt + 1) & 0x3FFF
        am, pm = self.lfo()
        left = right = 0
        for k in range(self.CH):
            self.fb[k] = [self.fb[k][1], self.fb_in[k]]
            pan = self.pan[k]
            am_off = (am << 1) >> ((1 << ((pan >> 4 & 3) ^ 3)) - 1)
            fbl, alg = self.fbalg[k] >> 3, self.fbalg[k] & 7
            outs = [0, 0, 0, 0]
            for i in range(4):
                outs[i] = self.op_step(k, i, self.eg_sub == 0, pm, pan & 7, am_off, fbl, alg,
                                       outs)
            self.fb_in[k] = outs[0]
            res = outs[3] >> 5
            for j in range(3):
                if ALG[alg][3][j]:
                    res = max(-257, min(256, res + (outs[j] >> 5)))
            if k == 5 and self.dac_en:
                res = self.dac - (512 if self.dac & 0x100 else 0)
            left += step0(res if pan & 0x80 else 0)
            right += step0(res if pan & 0x40 else 0)
        return scale(left), scale(right)


def step0(v):
    return v - 3 if v < 0 else v + 4


def scale(v):
    q = abs(v) * 4096 // 195
    return -q if v < 0 else q


# ---------------------------------------------------------------------------------------
# Script
# ---------------------------------------------------------------------------------------
class Script:
    def __init__(self):
        self.w = []
        self.t = 0

    def port(self, a, d):
        self.w.append((self.t, a, d))

    def reg(self, part, r, d):
        self.port(part * 2, r)
        self.port(part * 2 + 1, d)

    def ch(self, k, base, d):
        self.reg(k // 3, base + k % 3, d)

    def op(self, k, i, base, d):
        self.reg(k // 3, base + SLOT[i] * 4 + k % 3, d)

    def freq(self, k, block, fnum):
        self.ch(k, 0xA4, block << 3 | fnum >> 8)
        self.ch(k, 0xA0, fnum & 0xFF)

    def key(self, k, mask):
        self.reg(0, 0x28, mask << 4 | (k // 3) << 2 | k % 3)

    def patch(self, k, alg, fb, ops):
        self.ch(k, 0xB0, fb << 3 | alg)
        for i, p in enumerate(ops):
            for n, base in enumerate((0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90)):
                self.op(k, i, base, p[n])

    def timer_a(self, n):
        self.reg(0, 0x24, n >> 2)
        self.reg(0, 0x25, n & 3)

    def wait(self, n):
        self.t += n


def scenarios(rng):
    s = Script()
    s.wait(2)
    loud = (0x01, 0x00, 0x1F, 0x00, 0x00, 0x0F, 0)
    # 1. A tone per channel, each alone, then all six at full level with every pan.
    for k in range(6):
        s.patch(k, 7, 0, [loud] * 4)
        s.freq(k, 4, 0x269 + 40 * k)
        s.key(k, 0xF)
        s.wait(250)
        s.key(k, 0)
        s.wait(100)
    for k in range(6):
        s.ch(k, 0xB4, (k << 6) & 0xC0)
        s.key(k, 0xF)
    s.wait(400)
    for k in range(6):                              # all in phase: the output's limits
        s.ch(k, 0xB4, 0xC0)
        s.key(k, 0)
        s.freq(k, 4, 0x269)
    s.wait(150)
    for k in range(6):
        s.key(k, 0xF)
    s.wait(300)
    for k in range(6):
        s.key(k, 0)
    s.wait(150)
    # 2. Every algorithm with every feedback level, at levels that clip and that do not.
    for alg in range(8):
        for fb in range(8):
            k = (alg + fb) % 6
            s.patch(k, alg, fb, [rnd_op(rng) for _ in range(4)] if fb & 1 else [loud] * 4)
            s.freq(k, rng.randrange(8), rng.randrange(0x800))
            s.key(k, 0xF)
            s.wait(70)
            s.key(k, 0)
            s.wait(10)
    s.wait(300)
    # 3. Envelopes on the two parts: rates, key scales, sustain levels, partial key-ons.
    for ks in range(4):
        for rate in (1, 9, 18, 28, 31):
            k = (ks * 5 + rate) % 6
            s.patch(k, 7, 0, ((0x01, 0x10, ks << 6 | rate, rate, rate // 2,
                               (rate & 0xF) << 4 | rate >> 1, 0),
                              (0x02, 0x08, ks << 6 | 31, rate, rate, 0x80 | (rate & 0xF), 0),
                              (0x03, 0x20, ks << 6 | 31 - rate, 0, rate, 0xF0 | (rate & 0xF), 0),
                              (0x01, 0x00, ks << 6 | 20, 31 - rate, 0, 0x4F, 0)))
            s.freq(k, rng.randrange(8), rng.randrange(0x800))
            s.key(k, 0xF)
            s.wait(200 + 20 * rate)
            s.key(k, 0x5)
            s.wait(150)
            s.key(k, 0)
            s.wait(200)
    # 4. SSG-EG: every mode, one channel after another.
    for mode in range(8):
        k = mode % 6
        s.patch(k, 7 if mode & 1 else 4, 3,
                [(0x01, 0x00, 31 if mode & 4 else 25, 22 + i, 18, 0x47, 8 | mode)
                 for i in range(4)])
        s.freq(k, 3, 0x300)
        s.key(k, 0xF)
        s.wait(700)
        s.key(k, 0)
        s.wait(200)
    # 5. LFO: every rate with AM and PM on channels 1 and 6; AM with the LFO off.
    for k in (0, 5):
        s.patch(k, 7, 2, [(0x01, 0x08, 31, 0x80, 0, 0x0F, 0), (0x03, 0x10, 31, 0x00, 0, 0x0F, 0),
                          (0x02, 0x08, 31, 0x80, 0, 0x0F, 0), (0x01, 0x10, 31, 0x80, 0, 0x0F, 0)])
        s.freq(k, 5, 0x5A3)
        s.key(k, 0xF)
        s.ch(k, 0xB4, 0xF7)
    s.wait(200)
    for rate in range(8):
        s.reg(0, 0x22, 8 | rate)
        for ams in range(4):
            s.ch(0, 0xB4, 0xC0 | ams << 4 | (rate + ams) & 7)
            s.ch(5, 0xB4, 0xC0 | (3 - ams) << 4 | (rate * 3 + ams) & 7)
            s.wait(250 if rate < 6 else 120)
    s.reg(0, 0x22, 0)
    for k in (0, 5):
        s.key(k, 0)
        s.ch(k, 0xB4, 0xC0)
    s.wait(300)
    # 6. Channel 3: multi-frequency in modes 1 and 3, then CSM from timer A.
    s.patch(2, 7, 0, [(0x01, 0x10, 31, 0x00, 0, 0x0F, 0)] * 4)
    for m, (b, f) in enumerate(((2, 0x123), (3, 0x456), (4, 0x789))):
        s.reg(m & 1, 0xAC + m, b << 3 | f >> 8)     # the latch, from either part
        s.reg(0, 0xA8 + m, f & 0xFF)
        s.reg(1, 0xA8 + m, 0x55)                    # part II: no such register
    s.freq(2, 5, 0x234)
    s.reg(0, 0x27, 0x40)
    s.key(2, 0xF)
    s.wait(400)
    s.reg(0, 0x27, 0xC0)
    s.wait(200)
    s.reg(0, 0x27, 0x00)
    s.wait(200)
    s.key(2, 0)
    s.wait(150)
    s.patch(2, 4, 5, [(0x01, 0x08, 31, 0x10, 0, 0x08, 0)] * 4)
    for n in (1023, 1022, 1000, 950, 800):
        s.timer_a(n)
        s.reg(0, 0x27, 0x95)                        # CSM, load and enable A, reset A
        s.wait(6 * (1024 - n) + 40)
        s.reg(0, 0x27, 0x80)                        # still CSM, timer stopped
        s.wait(60)
    s.timer_a(1010)
    s.reg(0, 0x27, 0x41)                            # mode 1: no CSM key-on
    s.wait(100)
    # 7. Timers: both running, values changed on the way, flags reset apart.
    s.timer_a(900)
    s.reg(0, 0x26, 250)
    s.wait(5)                                       # off timer B's 16-sample boundary
    s.reg(0, 0x27, 0x3F)
    for n in range(40):
        s.wait(rng.randrange(1, 90))
        c = rng.randrange(6)
        if c == 0:
            s.timer_a(rng.randrange(900, 1024))
        elif c == 1:
            s.reg(0, 0x26, rng.randrange(245, 256))
        else:
            s.reg(0, 0x27, rng.choice((0x1F, 0x2F, 0x0F, 0x3F, 0x33, 0x3C, 0x0D, 0x3E, 0x3D)))
    s.reg(0, 0x27, 0x30)
    # 8. The DAC: every value, the ninth bit, pans, and channel 6 going on underneath.
    s.patch(5, 0, 6, [loud] * 4)
    s.freq(5, 4, 0x3B0)
    s.key(5, 0xF)
    s.wait(100)
    s.reg(0, 0x2B, 0x80)
    for d in range(256):
        s.reg(0, 0x2A, d)
        s.wait(1)
    for d in (0x00, 0x7F, 0x80, 0xFF):
        s.reg(0, 0x2A, d)
        s.reg(0, 0x2C, 0x08)
        s.wait(3)
        s.reg(0, 0x2C, 0xF7 & 0xD7)                 # every bit but D3 and the DAC test bit
        s.wait(3)
    for p in (0x80, 0x40, 0x00, 0xC0):
        s.ch(5, 0xB4, p)
        s.reg(0, 0x2A, 0x20)
        s.wait(5)
    s.reg(0, 0x2B, 0x7F)                            # only D7 counts
    s.wait(200)
    s.port(0, 0x2A)                                 # address once, then a run of samples
    s.reg(0, 0x2B, 0x80)
    s.port(0, 0x2A)
    for n in range(200):
        s.port(1, (n * 7) & 0xFF)
        s.wait(1)
    s.reg(0, 0x2B, 0x00)
    s.key(5, 0)
    s.wait(200)
    # 9. The address register: one for both parts.
    for k in (0, 3):
        s.patch(k, 7, 0, [loud] * 4)
        s.freq(k, 4, 0x200 + 50 * k)
        s.key(k, 0xF)
    s.wait(50)
    s.port(0, 0x40)                                 # channel 1's TL, through port 3
    s.port(3, 0x10)
    s.wait(60)
    s.port(2, 0x40)                                 # channel 4's, through port 1
    s.port(1, 0x18)
    s.wait(60)
    s.port(2, 0x28)                                 # part II has no $28
    s.port(3, 0x00)
    s.port(1, 0x00)
    s.wait(60)
    s.port(0, 0x28)                                 # $28 through port 3: not taken
    s.port(3, 0x00)
    s.wait(60)
    s.port(1, 0x00)                                 # through port 1: key off
    s.key(3, 0)
    s.reg(0, 0xA5, 0x22)                            # frequency latch across parts
    s.reg(1, 0xA1, 0x77)
    s.reg(1, 0xA7, 0x3F)                            # offset 3: ignored
    s.reg(0, 0xA3, 0x99)
    s.reg(0, 0xA2, 0x55)
    s.wait(200)
    # 10. Random traffic on every register, from both parts.
    for n in range(2200):
        for _ in range(rng.randrange(1, 9)):
            c = rng.randrange(100)
            if c < 55:
                s.reg(rng.randrange(2), rng.randrange(0x30, 0xB8), rng.randrange(256))
            elif c < 68:
                s.reg(0, 0x28, rng.randrange(256))
            elif c < 71:
                s.reg(0, 0x22, rng.randrange(16))
            elif c < 75:
                s.reg(0, 0x27, rng.randrange(256))
            elif c < 77:
                s.timer_a(rng.randrange(960, 1024))
            elif c < 78:
                s.reg(0, 0x26, rng.randrange(250, 256))
            elif c < 80:
                s.reg(0, 0x2B, rng.randrange(256) & (0x7F if rng.randrange(2) else 0xFF))
            elif c < 83:
                s.reg(0, rng.choice((0x2A, 0x2A, 0x2C)), rng.randrange(256) & 0xDF)
            elif c < 86:
                s.port(rng.randrange(4), rng.randrange(0x30, 0xB8))
            else:
                s.op(rng.randrange(6), rng.randrange(4), 0x50, rng.randrange(256) | 0x1C)
        s.wait(rng.randrange(1, 24))
    s.wait(400)
    return s


def main():
    if len(sys.argv) not in (2, 3):
        print(__doc__, file=sys.stderr)
        return 2
    rng = random.Random(int(sys.argv[2], 0) if len(sys.argv) == 3 else 0x2612)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    s = scenarios(rng)
    m = Ym2612()
    out = []
    k = 0
    for t in range(s.t):
        while k < len(s.w) and s.w[k][0] == t:
            m.port(s.w[k][1], s.w[k][2])
            k += 1
        left, right = m.sample()
        out.append(f"{left & 0x1FFFF:05x}{right & 0x1FFFF:05x}{m.flags:x}")
    with open(os.path.join(d, "md_fm_writes.hex"), "w") as f:
        f.write("\n".join(f"{t:06x}{a:x}{v:02x}" for t, a, v in s.w) + "\n")
    with open(os.path.join(d, "md_fm_expect.hex"), "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"{len(s.w)} port writes, {s.t} samples")
    return 0


if __name__ == "__main__":
    sys.exit(main())
