#!/usr/bin/env python3
#---------------------------------------------------------------------------------------
#  Copyright (c) 2026 It's All Digital to Me
#  SPDX-License-Identifier: CERN-OHL-P-2.0
#  Author: Kyle D. Gilsdorf
#  File:   scsp_ref.py
#
#  Saturn Gate 7 steps 3 to 5 (doc/SS_GATE7.md): our own model of the SCSP's slots, mixer
#  and DSP, from Sega's SCSP User's Manual (4.2.1 loop control, 4.2.2 EG, 4.2.3 FM,
#  4.2.4 volume, 4.2.5 pitch, 4.2.6 LFO, 4.2.7 mixer, 4.2.8 slot status, 4.3 and chapter
#  5 for the DSP, and "FM sound source method" 1-3) and the SCSP/DSP Assembler User's
#  Manual (the DSP's operations). Where the manuals give no number or no layout the
#  values are ours (decisions 1 and 2, marked VERIFY in doc/SS_HARDWARE.md);
#  hdl/ss_scsp_slot.sv and hdl/ss_scsp_dsp.sv compute the same thing, and
#  `make scsp_samples` compares the two sample for sample.
#
#  Input: the bench's log (+PCMLOG) and its sound RAM at the end (+PCMRAM, 512 KB).
#    O <l> <r>              a sample tick; the RTL's output there (hex, 16-bit)
#    W <idx> <be> <wdat>    a register write the slot engine applied (hex), in order,
#                           after the tick before it and before it computes that sample
#                           (the slots, MVOL / RBL / RBP, and the DSP's H'700-H'EDF)
#    E <l> <r>              EXTS as the slot engine took it for the sample's effect mix
#                           and DSP run (hex, 16-bit)
#    R <adr> <data>         a DSP read of sound RAM (byte address, word), in order
#  Each tick k the engine outputs what it computed after tick k-1, so O at tick k is
#  checked against the model's sample k-1. The R lines give what sound RAM held where
#  the model's DSP has not written; where it has, the model's own value must be the
#  same.
#
#  usage: scsp_ref.py LOG RAM [--stack STACKDUMP] [--dsp DSPDUMP]
#---------------------------------------------------------------------------------------
import sys, argparse

PF = 18                                         # phase: 17.18 fixed point, in samples
OFF, ATK, D1, D2, REL = 0, 1, 2, 3, 4
EXP = [round(65536 * 2 ** (-i / 64)) for i in range(64)]   # EXP[0] = 65536
# the LFO: its position (0-255) moves on once every LFO_N[LFOF] samples, 44100 / (256 f)
# for table 4.14's frequencies f
LFO_N = [1013, 907, 749, 638, 507, 442, 383, 313, 253, 221, 187, 157, 124, 108, 92, 76,
         60, 52, 44, 36, 28, 24, 20, 16, 12, 10, 8, 6, 4, 3, 2, 1]
NZ_TAPS = 0x12000                               # noise: 17-bit LFSR, x^17 + x^14 + 1
RI = 0x7FFFF                                    # a read index wraps at 2^19

# The DSP's 64-bit instruction (MPRO): where each field of figure 5.1 sits. Our own
# layout (decision 1, VERIFY): no Sega document gives it. name: (lowest bit, width).
# Bits 48, 32, 1 and 0 are unused. sw/tools/scsp_dsp_prog.py and hdl/ss_scsp_dsp.sv
# use the same table.
MPRO = {
    "TRA": (57, 7), "TWT": (56, 1), "TWA": (49, 7),
    "XSEL": (47, 1), "YSEL": (45, 2), "IRA": (39, 6), "IWT": (38, 1), "IWA": (33, 5),
    "TABLE": (31, 1), "MWT": (30, 1), "MRD": (29, 1), "EWT": (28, 1), "EWA": (24, 4),
    "ADRL": (23, 1), "FRCL": (22, 1), "SHFT": (20, 2), "YRL": (19, 1), "NEGB": (18, 1),
    "ZERO": (17, 1), "BSEL": (16, 1),
    "NOFL": (15, 1), "COEF": (9, 6), "MASA": (4, 5), "ADREB": (3, 1), "NXADR": (2, 1),
}


def gain(att):
    """Linear gain (Q16) of an attenuation in steps of 6/64 dB (TL bit 0 = 4 steps)."""
    if att >= 1024:
        return 0
    return EXP[att & 63] >> (att >> 6)


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def to_float(v):
    """DSP: 24-bit data to sound RAM's 16-bit form (NOFL 0). Ours (VERIFY): sign, a 4-bit
    shift e (the bits below the sign that repeat it, at most 11) and the 11 bits after
    the sign once shifted left by e."""
    v = sx(v, 24)
    s = (v >> 23) & 1
    e = 0
    while e < 11 and ((v >> (22 - e)) & 1) == s:
        e += 1
    return (s << 15) | (e << 11) | (((v << e) >> 12) & 0x7FF)


def from_float(w):
    """DSP: sound RAM's 16-bit form back to 24 bits (NOFL 0)."""
    s, e, m = (w >> 15) & 1, (w >> 11) & 15, w & 0x7FF
    return sx((s << 23) | (m << 12), 24) >> e


class Dsp:
    """The effect DSP (chapter 5, figure 5.1), one run of its 128 steps a sample. Each
    step reads its operands, multiplies and adds, then stores, in that order (the
    assembler's view of it; the SCSP's pipeline is not given: VERIFY)."""

    def __init__(self, scsp):
        self.s = scsp
        self.temp = [0] * 128                   # 24-bit, physical index
        self.mems = [0] * 32                    # 24-bit
        self.mixs = [0] * 16                    # 20-bit, this run's
        self.efreg = [0] * 16                   # 16-bit
        self.mdec = 0                           # MDEC_CT: down by one each run
        self.frc = self.adrs = self.yreg = self.sft = self.inp = 0
        self.wrote = {}                         # byte address: word the DSP wrote
        self.reads = None                       # the bench's R lines, in order
        self.rbad = 0

    def lw(self, idx):
        return self.s.reg[idx]

    def half(self, idx0, n):
        """16-bit word n of the area whose first longword is idx0."""
        lw = self.lw(idx0 + (n >> 1))
        return (lw >> 16) & 0xFFFF if (n & 1) == 0 else lw & 0xFFFF

    def write(self, idx, be, wdat):
        b = [(wdat >> 8 * i) & 0xFF for i in range(4)]
        if 0x300 <= idx < 0x380 or 0x380 <= idx < 0x3A0:   # TEMP or MEMS
            arr, i = (self.temp, idx - 0x300) if idx < 0x380 else (self.mems, idx - 0x380)
            v = arr[i]
            if be & 4:
                v = (v & ~0xFF) | b[2]                       # bits 7-0
            if be & 1:
                v = (v & ~0xFF00) | (b[0] << 8)              # bits 15-8
            if be & 2:
                v = (v & ~0xFF0000) | (b[1] << 16)           # bits 23-16
            arr[i] = v
        elif 0x3B0 <= idx < 0x3B8:                           # EFREG 2i, 2i + 1
            i = 2 * (idx - 0x3B0)
            for n, hb, lb in ((i, 3, 2), (i + 1, 1, 0)):
                v = self.efreg[n]
                if be >> hb & 1:
                    v = (v & 0xFF) | (b[hb] << 8)
                if be >> lb & 1:
                    v = (v & 0xFF00) | b[lb]
                self.efreg[n] = v
        # MIXS (H'E80-H'EBF) is the slots' each sample: a write there is lost

    def mem_read(self, a):
        if not self.reads:
            self.rbad += 1
            return 0
        ra, rd = self.reads.pop(0)
        if ra != a or (a in self.wrote and self.wrote[a] != rd):
            self.rbad += 1
            if self.rbad <= 10:
                print(f"scsp_ref: DSP read {ra:05x} = {rd:04x}; model {a:05x}"
                      + (f" = {self.wrote[a]:04x}" if a in self.wrote else ""))
        return self.wrote.get(a, rd)

    def run(self, exts):
        s = self.s
        r100 = s.reg[0x100]
        rbl, rbp = (r100 >> 7) & 3, r100 & 0x7F
        for step in range(128):
            w = (s.reg[0x200 + 2 * step] << 32) | s.reg[0x201 + 2 * step]
            f = {k: (w >> lsb) & ((1 << n) - 1) for k, (lsb, n) in MPRO.items()}
            ira = f["IRA"]
            if ira < 0x20:
                inp = self.mems[ira]
            elif ira < 0x30:
                inp = self.mixs[ira - 0x20] << 4
            elif ira < 0x32:
                inp = exts[ira - 0x30] << 8
            else:
                inp = 0
            inp = sx(inp, 24)
            t = sx(self.temp[(f["TRA"] + self.mdec) & 127], 24)
            x = inp if f["XSEL"] else t
            ys = f["YSEL"]
            if ys == 0:
                y = sx(self.frc, 13)
            elif ys == 1:
                y = sx(self.half(0x1C0, f["COEF"]) >> 3, 13)
            elif ys == 2:
                y = sx(self.yreg >> 7, 13)              # YREG bits 23-11
            else:
                y = self.yreg & 0xFFF                   # 0, YREG bits 15-4
            b = 0 if f["ZERO"] else (self.sft if f["BSEL"] else t)
            if f["NEGB"]:
                b = -b
            sft = sx(((x * y) >> 12) + b, 26)
            sh = f["SHFT"]
            v = sft << 1 if sh in (1, 2) else sft
            v = max(-0x800000, min(0x7FFFFF, v)) if sh in (0, 1) else sx(v, 24)
            if f["MRD"] or f["MWT"]:
                a = self.half(0x1E0, f["MASA"]) + f["NXADR"]
                if f["ADREB"]:
                    a += sx(self.adrs, 12)
                if not f["TABLE"]:
                    a += self.mdec
                a &= 0xFFFF
                if not f["TABLE"]:
                    a &= (0x2000 << rbl) - 1
                ba = ((rbp << 13) + 2 * a) & 0x7FFFE
                if f["MRD"]:
                    d = self.mem_read(ba)
                    self.inp = sx(d, 16) << 8 if f["NOFL"] else from_float(d)
                if f["MWT"]:
                    self.wrote[ba] = (v >> 8) & 0xFFFF if f["NOFL"] else to_float(v)
            if f["IWT"]:
                self.mems[f["IWA"]] = self.inp & 0xFFFFFF
            if f["TWT"]:
                self.temp[(f["TWA"] + self.mdec) & 127] = v & 0xFFFFFF
            if f["EWT"]:
                self.efreg[f["EWA"]] = (v >> 8) & 0xFFFF
            if f["FRCL"]:
                self.frc = v & 0xFFF if sh == 3 else (v >> 11) & 0x1FFF
            if f["ADRL"]:
                self.adrs = (v >> 12) & 0xFFF if sh == 3 else (inp >> 16) & 0xFFF
            if f["YRL"]:
                self.yreg = (inp >> 4) & 0xFFFFF
            self.sft = sft
        self.mdec = (self.mdec - 1) & 0xFFFF

    def state(self):
        return ([v & 0xFFFFFF for v in self.temp] + [v & 0xFFFFFF for v in self.mems]
                + [v & 0xFFFF for v in self.efreg])


class Slot:
    def __init__(self):
        self.st, self.eg, self.acc = OFF, 1023, 0
        self.phase, self.back, self.lpf = 0, False, False
        self.cv, self.cip, self.ca, self.cb = False, 0, 0, 0
        self.lpos, self.lcnt = 0, 0             # the LFO


class Scsp:
    def __init__(self, ram, dsp=False):
        self.ram = ram
        self.reg = [0] * 1024                   # longwords H'000-H'FFF, as written
        self.mvol = 0
        self.dsp_on = dsp       # the DSP runs and EFREG reaches the mix (off by default)
        self.dsp = Dsp(self)
        self.exts = [0, 0]                      # EXTS for this sample (E lines)
        self.slots = [Slot() for _ in range(32)]
        self.stack = [0] * 64
        self.hist = [0] * 4     # what the last four stack words visited held before
        self.nz = 1             # the noise generator
        self.k = 0                              # samples computed
        self.runs, self.snap = 0, None          # DSP runs; its state before the last

    # the slot's registers, 16-bit words +00 to +16
    def w(self, n, o):
        lw = self.reg[n * 8 + (o >> 2)]
        return (lw >> 16) & 0xFFFF if (o & 2) == 0 else lw & 0xFFFF

    def write(self, idx, be, wdat):
        if idx == 0x100 and be & 4:
            self.mvol = (wdat >> 16) & 15
        old = self.reg[idx]
        for b in range(4):
            if be >> b & 1:
                old = (old & ~(0xFF << 8 * b)) | (wdat & (0xFF << 8 * b))
        self.reg[idx] = old
        if idx >= 0x300:
            self.dsp.write(idx, be, wdat)
        if idx < 0x100 and (idx & 7) == 0 and (be & 8) and (wdat >> 28) & 1:   # KYONEX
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

    def lfo(self, ws, a, nz8):
        """ALFO (0-255) of waveform ws at position a: saw, square, triangle, noise."""
        if ws == 0:
            return a
        if ws == 1:
            return 0 if a < 128 else 255
        if ws == 2:
            return 2 * a if a < 128 else 511 - 2 * a
        return nz8

    def stk_put(self, k, v):
        """Slot pass at stack word k: v is written (None: STWINH, nothing written)."""
        self.hist = [self.stack[k]] + self.hist[:3]
        if v is not None:
            self.stack[k] = v & 0xFFFF

    def stk_get(self, k, sel):
        """Stack word for MDXSL / MDYSL sel. The four words before this slot's own are
        not written yet when it reads (the slot pipeline), so 3C-3F see their old data."""
        if sel >= 0x3C:
            return sx(self.hist[63 - sel], 16)
        return sx(self.stack[(k + sel) & 63], 16)

    def sample(self):
        suml = sumr = 0
        mixs = [0] * 16                         # the DSP's input this sample (20-bit)
        gen = self.k & 1
        for n, s in enumerate(self.slots):
            k = gen * 32 + n
            # the noise generator moves on once a slot
            b = self.nz & 1
            self.nz >>= 1
            if b:
                self.nz ^= NZ_TAPS
            nz = self.nz & 0xFFFF
            # the LFO: this sample's position, then it moves on
            w12 = self.w(n, 0x12)
            re, lfof = w12 >> 15, (w12 >> 10) & 31
            plfows, plfos = (w12 >> 8) & 3, (w12 >> 5) & 7
            alfows, alfos = (w12 >> 3) & 3, w12 & 7
            alfo = self.lfo(alfows, s.lpos, nz >> 8)
            plfo = sx(self.lfo(plfows, s.lpos, nz >> 8) ^ 0x80, 8)
            if re:
                s.lpos, s.lcnt = 0, 0
            else:
                s.lcnt += 1
                if s.lcnt >= LFO_N[lfof]:
                    s.lpos, s.lcnt = (s.lpos + 1) & 255, 0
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
                self.stk_put(k, None if si else 0)
                continue
            # FM: the average of the two stack words, MDL's shift, the displacement taken
            # to +-1024 samples (11 bits), added to the read position (taken away while
            # it moves backward)
            w0e = self.w(n, 0xE)
            mdl, mdx, mdy = w0e >> 12, (w0e >> 6) & 63, w0e & 63
            rp = s.phase
            if mdl >= 5:
                zd = (self.stk_get(k, mdx) + self.stk_get(k, mdy)) >> 1
                d = sx(zd << (mdl + 3), 29)
                rp = rp - d if s.back else rp + d
            # the data at the read position and the one after it
            ip = (rp >> PF) & RI
            if ssctl == 0:
                if not (s.cv and ip == s.cip):
                    if s.cv and ip == (s.cip + 1) & RI:
                        s.ca, s.cb = s.cb, self.fetch(n, (ip + 1) & RI)
                    else:
                        s.ca, s.cb = self.fetch(n, ip), self.fetch(n, (ip + 1) & RI)
                    s.cv, s.cip = True, ip
                xa, xb = s.ca, s.cb
            elif ssctl == 1:
                xa = xb = sx(nz, 16)            # noise
            else:
                xa = xb = 0                     # zero
            m = (0x7FFF if sbctl & 1 else 0) | (0x8000 if sbctl & 2 else 0)
            xa, xb = sx((xa & 0xFFFF) ^ m, 16), sx((xb & 0xFFFF) ^ m, 16)
            frac = (rp >> 8) & 0x3FF
            v = xa + (((xb - xa) * frac) >> 10)
            # level: EG, TL and ALFO (ALFOS 7: ALFO itself, 24 dB at FF; each step less
            # halves it)
            egv = 0 if (s.st == ATK and ho) else s.eg
            am = (alfo >> (7 - alfos)) if alfos else 0
            att = 0 if sd else egv + 4 * tl + am
            self.stk_put(k, None if si else (v * gain(att)) >> 16)
            # the DSP's input: IMXL's level (6 dB a step, as DISDL) into MIXS[ISEL], 4
            # bits below the slot's 16; no overflow protection (4.2.7)
            w14 = self.w(n, 0x14)
            isel, imxl = (w14 >> 3) & 15, w14 & 7
            if imxl:
                mixs[isel] = sx(mixs[isel] + ((v * gain(att + (7 - imxl) * 64)) >> 12), 20)
            if disdl:
                k = dipan & 15
                base = att + (7 - disdl) * 64
                pan = 1024 if k == 15 else 32 * k
                attl = base + (0 if dipan & 16 else pan)
                attr = base + (pan if dipan & 16 else 0)
                suml += (v * gain(attl)) >> 16
                sumr += (v * gain(attr)) >> 16
            # the read position moves
            # PLFO: PLFOS 7 moves 1024 + FNS by PLFO / 512 of itself; each step less halves it
            base = 1024 + fns
            if plfos:
                base += ((base * plfo) << (plfos - 1)) >> 15
            inc = base << (oct_ + 8)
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
        # the effect mix (table 4.24): EFREG 0-15 (the DSP's last run) with slot 0-15's
        # EFSDL / EFPAN, EXTS 0-1 with slot 16-17's, levels and pans as DISDL / DIPAN
        for j in range(18):
            w16 = self.w(j, 0x16)
            efsdl, efpan = (w16 >> 5) & 7, w16 & 31
            if not efsdl or (j < 16 and not self.dsp_on):
                continue
            v = sx(self.dsp.efreg[j] if j < 16 else self.exts[j - 16], 16)
            base = (7 - efsdl) * 64
            kk = efpan & 15
            pan = 1024 if kk == 15 else 32 * kk
            suml += (v * gain(base + (0 if efpan & 16 else pan))) >> 16
            sumr += (v * gain(base + (pan if efpan & 16 else 0))) >> 16
        # then the DSP's run for this sample, on this sample's MIXS
        if self.dsp_on:
            self.dsp.mixs = mixs
            self.snap = self.dsp.state()
            self.dsp.run(self.exts)
            self.runs += 1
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
    ap.add_argument("--dsp", help="the DSP on; the RTL's TEMP, MEMS and EFREG as its last "
                    "run began (176 hex words) and how many runs had begun")
    ap.add_argument("--quiet", action="store_true")
    a = ap.parse_args()
    ram = open(a.ram, "rb").read()
    assert len(ram) == 0x80000, "sound RAM image must be 512 KB"
    m = Scsp(ram, dsp=bool(a.dsp))
    lines = [line.split() for line in open(a.log)]
    m.dsp.reads = [(int(f[1], 16), int(f[2], 16)) for f in lines if f and f[0] == "R"]
    nreads = len(m.dsp.reads)
    have, res = False, (0, 0)
    ticks = bad = nonzero = 0
    peak = 0
    for f in lines:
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
        elif f[0] == "E":
            m.exts = [sx(int(f[1], 16), 16), sx(int(f[2], 16), 16)]
    sbad = 0
    if a.stack:
        rtl = [int(x, 16) for x in open(a.stack).read().split()]
        sbad = sum(1 for i in range(64) if rtl[i] != m.stack[i])
    msg = (f"scsp_ref: {ticks} samples, {bad} differ; {nonzero} not silent, peak {peak}"
           + (f"; sound stack {64 - sbad} of 64 words equal" if a.stack else ""))
    dbad = 0
    if a.dsp:
        # reads: every one the RTL made was the model's, in order; none left over
        rbad = m.dsp.rbad + len(m.dsp.reads)
        # what the DSP wrote to sound RAM: the RTL's at the end
        wbad = sum(1 for ad, v in m.dsp.wrote.items() if (ram[ad] << 8 | ram[ad + 1]) != v)
        # TEMP, MEMS and EFREG as the RTL's last run began
        f = open(a.dsp).read().split()
        runs, rtl = int(f[0]), [int(x, 16) for x in f[1:]]
        mine = m.snap if m.runs == runs else m.dsp.state()
        sbad2 = 1 if m.runs not in (runs, runs - 1) else sum(
            1 for i in range(176) if rtl[i] != mine[i])
        dbad = rbad + wbad + sbad2
        msg += (f"; DSP: {m.runs} runs, {nreads} reads ({rbad} wrong), "
                f"{len(m.dsp.wrote)} words written ({wbad} differ), "
                f"TEMP / MEMS / EFREG {176 - sbad2} of 176 equal")
    print(msg)
    sys.exit(1 if bad or sbad or dbad or ticks == 0 or nonzero == 0 else 0)


if __name__ == "__main__":
    main()
