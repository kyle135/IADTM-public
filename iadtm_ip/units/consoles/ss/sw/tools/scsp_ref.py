#!/usr/bin/env python3
#---------------------------------------------------------------------------------------
#  Copyright (c) 2026 It's All Digital to Me
#  SPDX-License-Identifier: CERN-OHL-P-2.0
#  Author: Kyle D. Gilsdorf
#  File:   scsp_ref.py
#
#  Saturn Gate 7 step 3 (doc/SS_GATE7.md): our own model of the SCSP's slots and direct
#  mixer, from Sega's SCSP User's Manual (4.2.1 loop control, 4.2.2 EG, 4.2.4 volume,
#  4.2.5 pitch, 4.2.7 mixer, 4.2.8 slot status). Where the manual gives no number the
#  values are ours (decision 2, marked VERIFY in doc/SS_HARDWARE.md); hdl/ss_scsp_slot.sv
#  computes the same thing, and `make scsp_samples` compares the two sample for sample.
#
#  Input: the bench's log (+PCMLOG) and its sound RAM at the end (+PCMRAM, 512 KB).
#    O <l> <r>              a sample tick; the RTL's output there (hex, 16-bit)
#    W <idx> <be> <wdat>    a register write the slot engine applied (hex), in order,
#                           after the tick before it and before it computes that sample
#  Each tick k the engine outputs what it computed after tick k-1, so O at tick k is
#  checked against the model's sample k-1.
#
#  usage: scsp_ref.py LOG RAM [--first N] [--stack STACKDUMP]
#---------------------------------------------------------------------------------------
import sys, argparse

PF = 18                                         # phase: 17.18 fixed point, in samples
OFF, ATK, D1, D2, REL = 0, 1, 2, 3, 4
EXP = [round(65536 * 2 ** (-i / 64)) for i in range(64)]   # EXP[0] = 65536


def gain(att):
    """Linear gain (Q16) of an attenuation in steps of 6/64 dB (TL bit 0 = 4 steps)."""
    if att >= 1024:
        return 0
    return EXP[att & 63] >> (att >> 6)


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


class Slot:
    def __init__(self):
        self.st, self.eg, self.acc = OFF, 1023, 0
        self.phase, self.back, self.lpf = 0, False, False
        self.cv, self.cip, self.ca, self.cb = False, 0, 0, 0


class Scsp:
    def __init__(self, ram):
        self.ram = ram
        self.reg = [0] * 256                    # longwords H'000-H'3FF, as written
        self.mvol = 0
        self.slots = [Slot() for _ in range(32)]
        self.stack = [0] * 64
        self.k = 0                              # samples computed

    # the slot's registers, 16-bit words +00 to +16
    def w(self, n, o):
        lw = self.reg[n * 8 + (o >> 2)]
        return (lw >> 16) & 0xFFFF if (o & 2) == 0 else lw & 0xFFFF

    def write(self, idx, be, wdat):
        if idx == 0x100:
            if be & 4:
                self.mvol = (wdat >> 16) & 15
            return
        old = self.reg[idx]
        for b in range(4):
            if be >> b & 1:
                old = (old & ~(0xFF << 8 * b)) | (wdat & (0xFF << 8 * b))
        self.reg[idx] = old
        if (idx & 7) == 0 and (be & 8) and (wdat >> 28) & 1:    # KYONEX
            self.key()

    def key(self):
        for n, s in enumerate(self.slots):
            kb = (self.w(n, 0) >> 11) & 1
            if kb and s.st in (OFF, REL):
                s.st, s.eg, s.acc = ATK, 1023, 0
                s.phase, s.back, s.lpf, s.cv = 0, False, False, False
            elif not kb and s.st in (ATK, D1, D2):
                s.st, s.acc = REL, 0

    def fetch(self, n, i):
        w0 = self.w(n, 0)
        sa = ((w0 & 15) << 16) | self.w(n, 2)
        if (w0 >> 4) & 1:                       # PCM8B
            a = (sa + i) & 0x7FFFF
            return sx(self.ram[a], 8) << 8
        a = ((sa & ~1) + 2 * i) & 0x7FFFF
        return sx((self.ram[a] << 8) | self.ram[a + 1], 16)

    def eff(self, n, r):
        if r == 0:
            return 0
        krs = (self.w(n, 0xA) >> 10) & 15
        oct_ = sx(self.w(n, 0x10) >> 11, 4)
        k = 0 if krs == 15 else min(15, max(0, krs + oct_))
        return min(63, 2 * r + k)

    def steps(self, s, e):
        inc = 0 if e == 0 else (4 + (e & 3)) << (e >> 2)
        t = s.acc + inc
        s.acc = t & 0x1FFF
        return t >> 13

    def sample(self):
        suml = sumr = 0
        gen = self.k & 1
        for n, s in enumerate(self.slots):
            w0 = self.w(n, 0)
            sbctl, ssctl, lpctl = (w0 >> 9) & 3, (w0 >> 7) & 3, (w0 >> 5) & 3
            lsa, lea = self.w(n, 4), self.w(n, 6)
            w8, wa, wc = self.w(n, 8), self.w(n, 0xA), self.w(n, 0xC)
            d2r, d1r, ho, ar = w8 >> 11, (w8 >> 6) & 31, (w8 >> 5) & 1, w8 & 31
            ls, dl, rr = (wa >> 14) & 1, (wa >> 5) & 31, wa & 31
            si, sd, tl = (wc >> 9) & 1, (wc >> 8) & 1, wc & 255
            w10 = self.w(n, 0x10)
            oct_, fns = sx(w10 >> 11, 4), w10 & 0x3FF
            w16 = self.w(n, 0x16)
            disdl, dipan = w16 >> 13, (w16 >> 8) & 31
            if s.st == OFF:
                if not si:
                    self.stack[gen * 32 + n] = 0
                continue
            # the data at the read position and the one after it
            ip = s.phase >> PF
            if ssctl == 0:
                if not (s.cv and ip == s.cip):
                    if s.cv and ip == s.cip + 1:
                        s.ca, s.cb = s.cb, self.fetch(n, ip + 1)
                    else:
                        s.ca, s.cb = self.fetch(n, ip), self.fetch(n, ip + 1)
                    s.cv, s.cip = True, ip
                xa, xb = s.ca, s.cb
            else:
                xa = xb = 0                     # noise (step 4) and zero
            m = (0x7FFF if sbctl & 1 else 0) | (0x8000 if sbctl & 2 else 0)
            xa, xb = sx((xa & 0xFFFF) ^ m, 16), sx((xb & 0xFFFF) ^ m, 16)
            frac = (s.phase >> 8) & 0x3FF
            v = xa + (((xb - xa) * frac) >> 10)
            # level
            egv = 0 if (s.st == ATK and ho) else s.eg
            att = 0 if sd else egv + 4 * tl
            if not si:
                self.stack[gen * 32 + n] = ((v * gain(att)) >> 16) & 0xFFFF
            if disdl:
                k = dipan & 15
                base = att + (7 - disdl) * 64
                pan = 1024 if k == 15 else 32 * k
                attl = base + (0 if dipan & 16 else pan)
                attr = base + (pan if dipan & 16 else 0)
                suml += (v * gain(attl)) >> 16
                sumr += (v * gain(attr)) >> 16
            # the read position moves
            inc = (1024 + fns) << (oct_ + 8)
            l0, l1 = lsa << PF, lea << PF
            p = s.phase
            if not s.back:
                p += inc
                if (p >> PF) >= lsa:
                    s.lpf = True
                if lpctl == 0:
                    if (p >> PF) >= lea:
                        s.st, s.eg = OFF, 1023
                        continue
                elif lpctl == 1:
                    if (p >> PF) >= lea:
                        p -= l1 - l0
                        if lea <= lsa or (p >> PF) >= lea:
                            p = l0
                elif lpctl == 2:
                    if (p >> PF) >= lsa:
                        s.back = True
                        p = l1 - (p - l0)
                        if p < l0 or p > l1:
                            p = l1
                else:
                    if (p >> PF) >= lea:
                        s.back = True
                        p = 2 * l1 - p
                        if p < l0:
                            p = l0
            else:
                p -= inc
                if lpctl == 3:
                    if p < l0:
                        s.back = False
                        p = 2 * l0 - p
                        if p > l1:
                            p = l1
                else:
                    if p < l0:
                        p += l1 - l0
                        if p < l0 or p > l1:
                            p = l1
            s.phase = p
            # the envelope
            if s.st == ATK:
                e = self.eff(n, ar)
                if e >= 62:
                    s.eg = 0
                else:
                    s.eg = max(0, s.eg - self.steps(s, e))
                if (s.lpf if ls else s.eg == 0):
                    s.st, s.acc = D1, 0
                    if ho:                      # a held attack: D1 from the top (fig. 4.8)
                        s.eg = 0
            elif s.st == D1:
                s.eg = min(1023, s.eg + self.steps(s, self.eff(n, d1r)))
                if (s.eg >> 5) >= dl:
                    s.st, s.acc = D2, 0
            elif s.st == D2:
                s.eg = min(1023, s.eg + self.steps(s, self.eff(n, d2r)))
            elif s.st == REL:
                s.eg = min(1023, s.eg + self.steps(s, self.eff(n, rr)))
                if s.eg == 1023:
                    s.st = OFF
        self.k += 1
        if self.mvol == 0:
            return 0, 0
        g = gain((15 - self.mvol) * 32)
        clamp = lambda x: max(-32768, min(32767, x))
        return clamp((suml * g) >> 16), clamp((sumr * g) >> 16)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("ram")
    ap.add_argument("--stack", help="the RTL's sound stack at the end (64 hex words)")
    ap.add_argument("--quiet", action="store_true")
    a = ap.parse_args()
    ram = open(a.ram, "rb").read()
    assert len(ram) == 0x80000, "sound RAM image must be 512 KB"
    m = Scsp(ram)
    have, res = False, (0, 0)
    ticks = bad = nonzero = 0
    peak = 0
    for line in open(a.log):
        f = line.split()
        if not f:
            continue
        if f[0] == "O":
            if have:
                res = m.sample()
            l, r = sx(int(f[1], 16), 16), sx(int(f[2], 16), 16)
            want = res if have else (0, 0)
            if (l, r) != want:
                bad += 1
                if bad <= 10:
                    print(f"scsp_ref: tick {ticks}: RTL {l} {r}, model {want[0]} {want[1]}")
            if l or r:
                nonzero += 1
            peak = max(peak, abs(l), abs(r))
            ticks += 1
            have = True
        elif f[0] == "W":
            m.write(int(f[1], 16), int(f[2], 16), int(f[3], 16))
    sbad = 0
    if a.stack:
        rtl = [int(x, 16) for x in open(a.stack).read().split()]
        sbad = sum(1 for i in range(64) if rtl[i] != m.stack[i])
    print(f"scsp_ref: {ticks} samples, {bad} differ; {nonzero} not silent, peak {peak}"
          + (f"; sound stack {64 - sbad} of 64 words equal" if a.stack else ""))
    sys.exit(1 if bad or sbad or ticks == 0 or nonzero == 0 else 0)


if __name__ == "__main__":
    main()
