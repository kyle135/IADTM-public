#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model and test scenarios for ng_fm, the YM2610's four FM channels (self-written).

Writes, into the output directory:
  ng_fm_writes.hex  one event per line, TTTTTTPRRDD (hex): before sample T, on port P
                    (0 = port A, 1 = port B) register R gets data D; P = 2 sets the mode
                    bits ($27 D7-D6) to D7-D6; P = 3 is a timer A overflow at the start
                    of sample T (R and D 0)
  ng_fm_expect.hex  per sample: left (5 hex digits, 18-bit two's complement), right (5)

The model follows hdl/ng_fm.sv's header with its own code. The sine and exponent tables
come from their formulas; the other tables are the chip's documented behavior.

usage: ng_fm_gen.py <output directory> [seed]   (the seed varies the random parts)
"""
import math
import os
import random
import sys

# ---------------------------------------------------------------------------------------
# Tables
# ---------------------------------------------------------------------------------------
# Quarter-wave log-sine, attenuation in 4.8 fixed point, and the exponent mantissa.
SIN = [round(-math.log2(math.sin((2 * i + 1) * math.pi / 1024)) * 256) for i in range(256)]
EXP = [round((2 ** (i / 256) - 1) * 1024) for i in range(256)]

# Envelope increments: for each 6-bit rate, eight 4-bit steps (step 0 in the low nibble).
INC = [
    0x00000000, 0x00000000, 0x10101010, 0x10101010,
    0x10101010, 0x10101010, 0x11101110, 0x11101110,
] + [0x10101010, 0x10111010, 0x11101110, 0x11111110] * 10 + [
    0x11111111, 0x21112111, 0x21212121, 0x22212221,
    0x22222222, 0x42224222, 0x42424242, 0x44424442,
    0x44444444, 0x84448444, 0x84848484, 0x88848884,
    0x88888888, 0x88888888, 0x88888888, 0x88888888,
]
assert len(INC) == 64

# Detune: phase-step offset for detune 1-3 (0 is always 0) by the 5-bit key code.
DT = [
    (0, 1, 2), (0, 1, 2), (0, 1, 2), (0, 1, 2), (1, 2, 2), (1, 2, 3), (1, 2, 3), (1, 2, 3),
    (1, 2, 4), (1, 3, 4), (1, 3, 4), (1, 3, 5), (2, 4, 5), (2, 4, 6), (2, 4, 6), (2, 5, 7),
    (2, 5, 8), (3, 6, 8), (3, 6, 9), (3, 7, 10), (4, 8, 11), (4, 8, 12), (4, 9, 13), (5, 10, 14),
    (5, 11, 16), (6, 12, 17), (6, 13, 19), (7, 14, 20), (8, 16, 22), (8, 16, 22), (8, 16, 22),
    (8, 16, 22),
]

# LFO PM: two right shifts of FNUM's top 7 bits, by PMS and the PM magnitude 0-7.
PM_SHIFT = [
    [0x77, 0x77, 0x77, 0x77, 0x77, 0x77, 0x77, 0x77],
    [0x77, 0x77, 0x77, 0x77, 0x72, 0x72, 0x72, 0x72],
    [0x77, 0x77, 0x77, 0x72, 0x72, 0x72, 0x17, 0x17],
    [0x77, 0x77, 0x72, 0x72, 0x17, 0x17, 0x12, 0x12],
    [0x77, 0x77, 0x72, 0x17, 0x17, 0x17, 0x12, 0x07],
    [0x77, 0x77, 0x17, 0x12, 0x07, 0x07, 0x02, 0x01],
    [0x77, 0x77, 0x17, 0x12, 0x07, 0x07, 0x02, 0x01],
    [0x77, 0x77, 0x17, 0x12, 0x07, 0x07, 0x02, 0x01],
]

LFO_MAX = [109, 78, 72, 68, 63, 45, 9, 6]

# Algorithms: modulation source of operators 2, 3 and 4 (0 none, 1-3 that operator's
# output, 5 = O1 + O2, 6 = O1 + O3, 7 = O2 + O3), and which of O1-O3 join O4 at the output.
ALG = [
    (1, 2, 3, (0, 0, 0)),
    (0, 5, 3, (0, 0, 0)),
    (0, 2, 6, (0, 0, 0)),
    (1, 0, 7, (0, 0, 0)),
    (1, 0, 3, (0, 1, 0)),
    (1, 1, 1, (0, 1, 1)),
    (1, 0, 0, (0, 1, 1)),
    (0, 0, 0, (1, 1, 1)),
]

ATT, DEC, SUS, REL = 0, 1, 2, 3
# Register slot (address bits 3-2) of each operator 1-4: S1, S2 (+8), S3 (+4), S4.
SLOT = (0, 2, 1, 3)


def op_volume(index, env, quiet):
    """14-bit signed output of an operator at a 10-bit phase index and attenuation env."""
    if quiet:
        return 0
    i = index & 0x3FF
    q = (~i & 0xFF) if i & 0x100 else (i & 0xFF)
    x = SIN[q] + (env << 2)
    v = (((EXP[255 - (x & 0xFF)]) | 0x400) << 2) >> (x >> 8)
    return -v if i & 0x200 else v


class Op:
    def __init__(self):
        self.phase = 0
        self.att = 0x3FF
        self.st = REL
        self.inv = 0
        self.key = 0
        self.kon = 0          # key on from register $28
        self.kcsm = 0         # key on from CSM, for one sample


class Fm:
    def __init__(self):
        # Operator registers by (channel, operator): $30, $40, ..., $90.
        self.opreg = [[[0] * 7 for _ in range(4)] for _ in range(4)]
        self.flo = [0] * 4
        self.fhi = [0] * 4
        self.fbalg = [0] * 4
        self.pan = [0xC0] * 4
        self.mlo = [0] * 3
        self.mhi = [0] * 3
        self.lat = 0
        self.lat_m = 0
        self.lfo_en = 0
        self.lfo_rate = 0
        self.mode = 0
        self.ops = [[Op() for _ in range(4)] for _ in range(4)]
        self.fb = [[0, 0] for _ in range(4)]
        self.fb_in = [0] * 4
        self.eg_sub = 0
        self.eg_cnt = 0
        self.lfo_cnt = 0

    # Channels 0-3 are the chip's 1, 2, 4, 5: port A offsets 1, 2; port B offsets 1, 2.
    def write(self, port, r, d):
        if port == 0 and r == 0x22:
            self.lfo_en, self.lfo_rate = (d >> 3) & 1, d & 7
            return
        if port == 0 and r == 0x28:
            k = {1: 0, 2: 1, 5: 2, 6: 3}.get(d & 7)
            if k is not None:
                for i in range(4):
                    self.ops[k][i].kon = (d >> (4 + i)) & 1
            return
        if r < 0x30 or r > 0xB7:
            return
        off = r & 3
        if (r & 0xF0) == 0xA0:
            if off == 3:
                return
            if r & 0x08:
                if r & 0x04:
                    self.lat_m = d & 0x3F
                elif port == 0:
                    self.mlo[off] = d
                    self.mhi[off] = self.lat_m
            else:
                if r & 0x04:
                    self.lat = d & 0x3F
                elif off != 0:
                    k = port * 2 + off - 1
                    self.flo[k] = d
                    self.fhi[k] = self.lat
            return
        if off == 0 or off == 3:
            return
        k = port * 2 + off - 1
        if r >= 0xB0:
            if r < 0xB4:
                self.fbalg[k] = d & 0x3F
            else:
                self.pan[k] = d
            return
        i = SLOT.index((r >> 2) & 3)
        self.opreg[k][i][(r >> 4) - 3] = d

    def block_freq(self, k, i):
        if k == 1 and self.mode != 0 and i != 3:
            m = (1, 2, 0)[i]
            return (self.mhi[m] << 8) | self.mlo[m]
        return (self.fhi[k] << 8) | self.flo[k]

    def sample(self, csm):
        if csm and self.mode == 2:
            for op in self.ops[1]:
                op.kcsm = 1
        # Envelope clock: one tick every third sample.
        self.eg_sub += 1
        if self.eg_sub == 3:
            self.eg_sub = 0
            self.eg_cnt = (self.eg_cnt + 1) & 0x3FFF
        eg_tick = self.eg_sub == 0
        # LFO
        if not self.lfo_en:
            self.lfo_cnt = 0
            am, pm = 0x3F, 0
        else:
            sub = self.lfo_cnt & 0xFF
            if sub >= LFO_MAX[self.lfo_rate]:
                self.lfo_cnt = ((((self.lfo_cnt >> 8) + 1) << 8) | 2) & 0x7FFF
            else:
                self.lfo_cnt += 1
            c = self.lfo_cnt
            am = ((c >> 8) & 0x3F) ^ (0 if c & 0x4000 else 0x3F)
            pm = ((c >> 10) & 7) ^ (7 if c & 0x2000 else 0)
            if c & 0x4000:
                pm = -pm
        left = right = 0
        for k in range(4):
            self.fb[k] = [self.fb[k][1], self.fb_in[k]]
            pan = self.pan[k]
            ams, pms = (pan >> 4) & 3, pan & 7
            am_off = (am << 1) >> ((1 << (ams ^ 3)) - 1)
            fbl, alg = (self.fbalg[k] >> 3) & 7, self.fbalg[k] & 7
            outs = [0, 0, 0, 0]
            for i in range(4):
                outs[i] = self.op_step(k, i, eg_tick, pm, pms, am_off, fbl, alg, outs)
            self.fb_in[k] = outs[0]
            sel = ALG[alg][3]
            res = outs[3] >> 1
            for j in range(3):
                if sel[j]:
                    res = max(-32768, min(32767, res + (outs[j] >> 1)))
            if pan & 0x80:
                left += res
            if pan & 0x40:
                right += res
        return left, right

    def op_step(self, k, i, eg_tick, pm, pms, am_off, fbl, alg, outs):
        op = self.ops[k][i]
        dtmul, tl, ksar, amdr, sr, slrr, ssg = self.opreg[k][i]
        bf = self.block_freq(k, i)
        kc = ((bf >> 10) & 0xF) << 1 | ((0xFE80 >> ((bf >> 7) & 0xF)) & 1)
        ksr = kc >> (((ksar >> 6) & 3) ^ 3)

        def rate(raw):
            return 0 if raw == 0 else min(raw + ksr, 63)
        rates = (rate((ksar & 0x1F) * 2), rate((amdr & 0x1F) * 2), rate((sr & 0x1F) * 2),
                 rate((slrr & 0xF) * 4 + 2))
        sl = slrr >> 4
        sus = (sl | 0x10 if sl == 15 else sl) << 5
        ssg_en, ssg_mode = (ssg >> 3) & 1, ssg & 7
        # Key state
        key = op.kon | op.kcsm
        op.kcsm = 0
        if key != op.key:
            op.key = key
            if key:
                if op.st != ATT:
                    op.st = ATT
                    op.inv = ssg_en & (ssg_mode >> 2)
                    op.phase = 0
                    if rates[ATT] >= 62:
                        op.att = 0
            elif op.st != REL:
                op.st = REL
                if op.inv:
                    op.att = (0x200 - op.att) & 0x3FF
                    op.inv = 0
        # SSG-EG
        if not ssg_en:
            op.inv = 0
        elif op.att & 0x200:
            if ssg_mode & 1:
                op.inv = ((ssg_mode >> 2) ^ (ssg_mode >> 1)) & 1
                if op.st != ATT:
                    op.att = 0x200 if op.inv else 0x3FF
            else:
                op.inv ^= (ssg_mode >> 1) & 1
                if op.st in (DEC, SUS):
                    op.st = ATT
                    if rates[ATT] >= 62:
                        op.att = 0
                if not ssg_mode & 2:
                    op.phase = 0
            if op.st == REL:
                op.att = 0x3FF
        # Envelope
        if eg_tick:
            if op.st == ATT and op.att == 0:
                op.st = DEC
            if op.st == DEC and op.att >= sus:
                op.st = SUS
            r = rates[op.st]
            rs = r >> 2
            sh = self.eg_cnt << rs
            if sh & 0x7FF == 0:
                idx = (sh >> 11) & 7 if rs <= 11 else self.eg_cnt & 7
                inc = (INC[r] >> (4 * idx)) & 0xF
                if op.st == ATT:
                    if r < 62:
                        op.att -= -(-((op.att + 1) * inc) // 16)
                else:
                    if not ssg_en:
                        op.att += inc
                    elif op.att < 0x200:
                        op.att += 4 * inc
                    if op.att >= 0x400:
                        op.att = 0x3FF
        # Phase
        fnum = (bf & 0x7FF) << 1
        if pms:
            sh = PM_SHIFT[pms][abs(pm)]
            fb7 = (bf >> 4) & 0x7F
            adj = (fb7 >> (sh & 0xF)) + (fb7 >> (sh >> 4))
            if pms > 5:
                adj <<= pms - 5
            adj >>= 2
            fnum = (fnum + (-adj if pm < 0 else adj)) & 0xFFF
        step = (fnum << ((bf >> 11) & 7)) >> 2
        dt = (dtmul >> 4) & 7
        d = DT[kc][(dt & 3) - 1] if dt & 3 else 0
        step = (step + (-d if dt & 4 else d)) & 0x1FFFF
        mul = (dtmul & 0xF) * 2 or 1
        op.phase = (op.phase + ((step * mul) >> 1)) & 0xFFFFF
        # Output
        env = op.att
        if op.inv:
            env = (0x200 - env) & 0x3FF
        if amdr & 0x80:
            env += am_off
        env = min(env + ((tl & 0x7F) << 3), 0x3FF)
        if i == 0:
            mod = (self.fb[k][0] + self.fb[k][1]) >> (10 - fbl) if fbl else 0
        else:
            o1, o2, o3 = outs[0], outs[1], outs[2]
            mod = (0, o1, o2, o3, 0, o1 + o2, o1 + o3, o2 + o3)[ALG[alg][i - 1]] >> 1
        return op_volume((op.phase >> 10) + mod, env, op.att > 0x380)


# ---------------------------------------------------------------------------------------
# Scenarios
# ---------------------------------------------------------------------------------------
class Script:
    def __init__(self):
        self.w = []
        self.t = 0

    def raw(self, port, r, d):
        self.w.append((self.t, port, r, d))

    def mode(self, m):
        self.raw(2, 0, m << 6)

    def csm(self):
        self.raw(3, 0, 0)

    def ch(self, k, base, d):
        self.raw(k >> 1, base + (k & 1) + 1, d)

    def op(self, k, i, base, d):
        self.raw(k >> 1, base + SLOT[i] * 4 + (k & 1) + 1, d)

    def freq(self, k, block, fnum):
        self.ch(k, 0xA4, (block << 3) | (fnum >> 8))
        self.ch(k, 0xA0, fnum & 0xFF)

    def key(self, k, mask):
        self.raw(0, 0x28, (mask << 4) | (1, 2, 5, 6)[k])

    def patch(self, k, alg, fb, ops):
        self.ch(k, 0xB0, (fb << 3) | alg)
        for i, p in enumerate(ops):
            for n, base in enumerate((0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90)):
                self.op(k, i, base, p[n])

    def wait(self, n):
        self.t += n


def rnd_op(rng):
    return (rng.randrange(0x80), rng.randrange(0x50), (rng.randrange(4) << 6) | rng.randrange(18, 32),
            rng.randrange(32) | (rng.randrange(2) << 7), rng.randrange(32),
            (rng.randrange(16) << 4) | rng.randrange(16), 0)


def scenarios(rng):
    s = Script()
    s.wait(2)
    loud = (0x01, 0x00, 0x1F, 0x00, 0x00, 0x0F, 0)
    # 1. One simple tone per channel, each alone, then all four with every pan.
    for k in range(4):
        s.patch(k, 7, 0, [loud] * 4)
        s.freq(k, 4, 0x269 + 40 * k)
        s.key(k, 0xF)
        s.wait(300)
        s.key(k, 0)
        s.wait(120)
    for k in range(4):
        s.ch(k, 0xB4, (k << 6) & 0xC0)
        s.key(k, 0xF)
    s.wait(400)
    for k in range(4):
        s.key(k, 0)
        s.ch(k, 0xB4, 0xC0)
    s.wait(150)
    # 2. Every algorithm with every feedback level, random operators.
    for alg in range(8):
        for fb in range(8):
            k = rng.randrange(4)
            s.patch(k, alg, fb, [rnd_op(rng) for _ in range(4)])
            s.freq(k, rng.randrange(8), rng.randrange(0x800))
            s.key(k, 0xF)
            s.wait(70)
            s.key(k, 0)
            s.wait(10)
    s.wait(300)
    # 3. Envelopes: rate sweeps with every key scale, sustain levels and partial key-ons.
    for ks in range(4):
        for rate in (1, 4, 9, 15, 22, 28, 31):
            k = (ks + rate) & 3
            p = ((0x01, 0x10, (ks << 6) | rate, rate, rate // 2, (rate & 0xF) << 4 | (rate >> 1), 0),
                 (0x02, 0x08, (ks << 6) | 31, rate, rate, 0x80 | (rate & 0xF), 0),
                 (0x03, 0x20, (ks << 6) | (31 - rate), 0, rate, 0xF0 | (rate & 0xF), 0),
                 (0x01, 0x00, (ks << 6) | 20, 31 - rate, 0, 0x4F, 0))
            s.patch(k, 7, 0, p)
            s.freq(k, rng.randrange(8), rng.randrange(0x800))
            s.key(k, 0xF)
            s.wait(250 + 40 * rate)
            s.key(k, 0x5)
            s.wait(200)
            s.key(k, 0x0)
            s.wait(300)
    s.wait(400)
    # 4. SSG-EG: every mode, keyed on and off, with fast and instant attacks.
    for mode in range(8):
        for ar in (31, 25):
            k = mode & 3
            p = [(0x01, 0x00, ar, 22 + i, 18, 0x47, 0x08 | mode) for i in range(4)]
            s.patch(k, 7 if mode & 1 else 4, 3, p)
            s.freq(k, 3, 0x300)
            s.key(k, 0xF)
            s.wait(900)
            s.key(k, 0)
            s.wait(250)
    # SSG-EG switched on and off during a note.
    s.patch(2, 7, 0, [(0x01, 0x00, 31, 25, 12, 0x3A, 0)] * 4)
    s.key(2, 0xF)
    s.wait(200)
    for i in range(4):
        s.op(2, i, 0x90, 0x08 | (i * 2))
    s.wait(600)
    for i in range(4):
        s.op(2, i, 0x90, 0)
    s.wait(300)
    s.key(2, 0)
    s.wait(400)
    # 5. LFO: every rate, AMS and PMS, AM on some operators; also AM with the LFO off.
    s.patch(0, 7, 2, [(0x01, 0x00, 31, 0x80, 0, 0x0F, 0), (0x03, 0x04, 31, 0x00, 0, 0x0F, 0),
                      (0x02, 0x00, 31, 0x80, 0, 0x0F, 0), (0x01, 0x10, 31, 0x80, 0, 0x0F, 0)])
    s.freq(0, 5, 0x5A3)
    s.key(0, 0xF)
    s.ch(0, 0xB4, 0xF0 | 7)
    s.wait(300)                                    # LFO off: AM adds $3F x 2
    for rate in range(8):
        s.raw(0, 0x22, 0x08 | rate)
        for ams in range(4):
            s.ch(0, 0xB4, 0xC0 | (ams << 4) | ((rate + ams) & 7))
            s.wait(220 if rate < 6 else 120)
    s.raw(0, 0x22, 0x0F)
    for pms in range(8):
        s.ch(0, 0xB4, 0xC0 | 0x30 | pms)
        s.freq(0, pms, 0x7FF - 37 * pms)
        s.wait(300)
    s.raw(0, 0x22, 0x08)
    s.wait(16000)                                  # one full slow LFO cycle, PMS 7
    s.raw(0, 0x22, 0x00)
    s.key(0, 0)
    s.ch(0, 0xB4, 0xC0)
    s.wait(300)
    # 6. Multi-frequency and CSM on channel 1 (the chip's channel 2).
    s.patch(1, 7, 0, [(0x01, 0x00, 31, 0x00, 0, 0x0F, 0)] * 4)
    for m, (b, f) in enumerate(((2, 0x123), (3, 0x456), (4, 0x789))):
        s.raw(0, 0xAC + m, (b << 3) | (f >> 8))
        s.raw(0, 0xA8 + m, f & 0xFF)
    s.freq(1, 5, 0x234)
    s.mode(1)
    s.key(1, 0xF)
    s.wait(500)
    s.mode(0)
    s.wait(200)
    s.key(1, 0)
    s.wait(200)
    s.mode(2)
    s.patch(1, 4, 5, [(0x01, 0x00, 31, 0x10, 0, 0x08, 0)] * 4)
    for n in range(20):
        s.csm()
        s.wait(25 + 7 * n)
    s.key(1, 0x3)
    for n in range(10):
        s.csm()
        s.wait(40)
    s.key(1, 0)
    s.csm()
    s.wait(1)
    s.csm()
    s.wait(300)
    s.mode(1)
    s.csm()                                        # mode 1: no CSM key-on
    s.wait(100)
    s.mode(0)
    # 7. Frequency latches: shared between channels and ports; A0 alone; AC from port B.
    s.patch(3, 7, 0, [loud] * 4)
    s.patch(2, 7, 0, [loud] * 4)
    s.key(3, 0xF)
    s.key(2, 0xF)
    s.raw(0, 0xA5, 0x22)                            # latch from port A, channel 2's A5
    s.raw(1, 0xA1, 0x77)                            # port B channel 1 (ours 2) takes it
    s.wait(150)
    s.raw(1, 0xA2, 0x10)                            # A2 alone: the same latch again
    s.wait(150)
    s.raw(1, 0xA4, 0x31)                            # latch from port B, channel 0's A4
    s.raw(1, 0xA7, 0x3F)                            # offset 3: ignored, latch kept
    s.raw(1, 0xA3, 0x99)                            # offset 3: ignored
    s.raw(0, 0xA2, 0x55)                            # port A channel 2 (ours 1)
    s.raw(1, 0xAD, 0x19)                            # multi latch from port B
    s.raw(0, 0xA9, 0x66)
    s.mode(1)
    s.key(1, 0xF)
    s.wait(200)
    s.mode(0)
    for k in range(4):
        s.key(k, 0)
    s.wait(200)
    # 8. Detune and multiple at the ends of the range; key codes without a channel.
    for k in range(4):
        dt = (k * 2 + 1) & 7
        s.patch(k, 7, 0, [((dt << 4) | m, 0x00, 31, 0, 0, 0x0F, 0) for m in (0, 1, 7, 15)])
        s.ch(k, 0xA4, 0x3F if k & 1 else 0x00)
        s.ch(k, 0xA0, 0xFF if k & 1 else 0x03)
        s.key(k, 0xF)
    s.wait(400)
    for code in (0, 3, 4, 7):
        s.raw(0, 0x28, code)                        # no channel there: nothing changes
    s.wait(100)
    for k in range(4):
        for dt in range(8):
            for i in range(4):
                s.op(k, i, 0x30, (dt << 4) | (i * 5 % 16))
            s.wait(20)
        s.key(k, 0)
    s.wait(200)
    # 9. Random traffic: any FM register, keys, mode and CSM, LFO.
    regs = list(range(0x30, 0xB8))
    for n in range(2500):
        for _ in range(rng.randrange(1, 9)):
            c = rng.randrange(100)
            if c < 60:
                s.raw(rng.randrange(2), rng.choice(regs), rng.randrange(256))
            elif c < 72:
                s.raw(0, 0x28, rng.randrange(256))
            elif c < 76:
                s.raw(0, 0x22, rng.randrange(16))
            elif c < 80:
                s.mode(rng.randrange(3))
            elif c < 84:
                s.raw(rng.randrange(2), rng.choice((0xA0, 0xA1, 0xA2, 0xA4, 0xA5, 0xA6,
                                                    0xA8, 0xA9, 0xAA, 0xAC, 0xAD, 0xAE)),
                      rng.randrange(256))
            else:
                k = rng.randrange(4)
                s.op(k, rng.randrange(4), 0x50, rng.randrange(256) | 0x1C)
        if rng.randrange(6) == 0:
            s.csm()
        s.wait(rng.randrange(2, 30))
    s.wait(500)
    return s


def main():
    if len(sys.argv) not in (2, 3):
        print(__doc__, file=sys.stderr)
        return 2
    rng = random.Random(int(sys.argv[2], 0) if len(sys.argv) == 3 else 0x4E470F30)
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    s = scenarios(rng)
    total = s.t
    m = Fm()
    out = []
    k = 0
    w = s.w
    for smp in range(total):
        csm = False
        while k < len(w) and w[k][0] == smp:
            _, p, r, v = w[k]
            if p < 2:
                m.write(p, r, v)
            elif p == 2:
                m.mode = v >> 6
            else:
                csm = True
            k += 1
        out.append(m.sample(csm))
    with open(os.path.join(d, "ng_fm_writes.hex"), "w") as f:
        f.write("\n".join(f"{t:06x}{p:01x}{r:02x}{v:02x}" for t, p, r, v in w) + "\n")
    with open(os.path.join(d, "ng_fm_expect.hex"), "w") as f:
        f.write("\n".join(f"{l & 0x3FFFF:05x}{r & 0x3FFFF:05x}" for l, r in out) + "\n")
    print(f"{len(w)} writes, {total} samples")
    return 0


if __name__ == "__main__":
    sys.exit(main())
