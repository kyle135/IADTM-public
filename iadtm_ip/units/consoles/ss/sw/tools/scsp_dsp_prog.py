#!/usr/bin/env python3
#---------------------------------------------------------------------------------------
#  Copyright (c) 2026 It's All Digital to Me
#  SPDX-License-Identifier: CERN-OHL-P-2.0
#  Author: Kyle D. Gilsdorf
#  File:   scsp_dsp_prog.py
#
#  Saturn Gate 7 step 5 (doc/SS_GATE7.md): the DSP programs sw/snd/snd_pcm.s loads, in
#  our instruction layout (scsp_ref.py's MPRO table: decision 1, VERIFY). Written as an
#  include file for vasm: for each program its 128 MPRO steps (4 words each, bits 63-48
#  first, as H'800 + 8 s holds them), 64 COEF words and 32 MADRS words.
#
#    echo   a stereo echo of MIXS 0 and 1 (the assembler manual's example, figure of
#           its chapter 6, on the slots instead of EXTS), with each memory form (NOFL 0
#           and 1), ADREG from INPUTS (LDA) and the shifter, YREG's two views, FRC_REG,
#           NEGB, the four SHFT modes, EXTS and TEMP's ring; EFREG 0-5
#    rnd1-3 random words: every field and the unused bits at random, with MRD and MWT
#           one step in eight each (sound RAM's time); random COEF and MADRS
#    zero   all 0: the DSP does nothing (TEMP, MEMS and EFREG then keep what the 68000
#           writes)
#
#  usage: scsp_dsp_prog.py OUT.inc
#---------------------------------------------------------------------------------------
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scsp_ref import MPRO                       # noqa: E402


def enc(**f):
    w = 0
    for k, v in f.items():
        lsb, n = MPRO[k]
        assert 0 <= v < (1 << n), (k, v)
        w |= v << lsb
    return w


def coef(x):
    """A coefficient (1.0 = 4096) as COEF's word: 13 bits in bits 15-3."""
    return (int(x * 4096) & 0x1FFF) << 3


def echo():
    p = []
    # left: MIXS 0 through a delay of MADRS 1 - MADRS 0 samples, fed back through a
    # first-order filter (TEMP 0, TEMP 1 a sample later)
    p += [enc(MRD=1, IWT=1, IWA=0, MASA=1),                         # MEMS00 = MR[raL + DEC]
          enc(MRD=1, IWT=1, IWA=1, MASA=1, NXADR=1, NOFL=1),        # MEMS01: MR[raL+DEC+1]
          enc(XSEL=1, IRA=0, YSEL=1, COEF=1, ZERO=1),               # MEMS00 * C0
          enc(XSEL=1, IRA=1, YSEL=1, COEF=2, BSEL=1),               # + MEMS01 * C1
          enc(TRA=1, YSEL=1, COEF=3, BSEL=1, TWT=1, TWA=0),         # + TEMP01 * C2 > TEMP00
          enc(XSEL=1, IRA=0x20, YSEL=1, COEF=4, ZERO=1),            # MIXS0 * send
          enc(TRA=0, YSEL=1, COEF=5, BSEL=1, MWT=1, MASA=0),        # + TEMP00 * fb > MW[waL]
          enc(XSEL=1, IRA=0x20, YSEL=1, COEF=6, ZERO=1),            # MIXS0 * direct
          enc(XSEL=1, IRA=0, YSEL=1, COEF=7, BSEL=1, EWT=1, EWA=0)] # + MEMS00 * return
    # right: the same on MIXS 1, the memory in its 16-bit form (NOFL 1), x2 shifts
    p += [enc(MRD=1, IWT=1, IWA=2, MASA=3, NOFL=1),
          enc(XSEL=1, IRA=2, YSEL=1, COEF=1, ZERO=1),
          enc(TRA=3, YSEL=1, COEF=3, BSEL=1, TWT=1, TWA=2, SHFT=1),
          enc(XSEL=1, IRA=0x21, YSEL=1, COEF=4, ZERO=1),
          enc(TRA=2, YSEL=1, COEF=5, BSEL=1, MWT=1, MASA=2, NOFL=1),
          enc(XSEL=1, IRA=0x21, YSEL=1, COEF=6, ZERO=1),
          enc(XSEL=1, IRA=2, YSEL=1, COEF=7, BSEL=1, EWT=1, EWA=1, SHFT=2)]
    # YREG: load MIXS0 (LDY), then multiply TEMP00 by its two views; NEGB
    p += [enc(XSEL=1, IRA=0x20, YRL=1, ZERO=1),
          enc(TRA=0, YSEL=2, ZERO=1),
          enc(TRA=0, YSEL=3, BSEL=1, NEGB=1, EWT=1, EWA=2)]
    # FRC_REG from the shifter (both modes), used as Y
    p += [enc(XSEL=1, IRA=0x21, YSEL=1, COEF=8, ZERO=1, FRCL=1),
          enc(XSEL=1, IRA=0x20, YSEL=0, ZERO=1),
          enc(XSEL=1, IRA=0x21, YSEL=1, COEF=8, ZERO=1, FRCL=1, SHFT=3),
          enc(XSEL=1, IRA=0x20, YSEL=0, BSEL=1, EWT=1, EWA=3, SHFT=3)]
    # ADRS_REG: from INPUTS (LDA, MIXS0's top bits), then from the shifter (S3); a read
    # at TABLE 1 through it
    p += [enc(XSEL=1, IRA=0x20, ADRL=1, ZERO=1),
          enc(MRD=1, IWT=1, IWA=4, MASA=4, ADREB=1, TABLE=1),
          enc(XSEL=1, IRA=0x20, YSEL=1, COEF=9, ZERO=1, ADRL=1, SHFT=3),
          enc(MRD=1, IWT=1, IWA=5, MASA=4, ADREB=1, NXADR=1),
          enc(XSEL=1, IRA=4, YSEL=1, COEF=10, ZERO=1),
          enc(XSEL=1, IRA=5, YSEL=1, COEF=10, BSEL=1, EWT=1, EWA=4)]
    # EXTS 0 and 1 into EFREG 5 and TEMP's ring a while back
    p += [enc(XSEL=1, IRA=0x30, YSEL=1, COEF=11, ZERO=1),
          enc(XSEL=1, IRA=0x31, YSEL=1, COEF=11, BSEL=1, TWT=1, TWA=0x40),
          enc(TRA=0x50, YSEL=1, COEF=12, ZERO=1, EWT=1, EWA=5)]
    p += [0] * (128 - len(p))
    c = [0] * 64
    c[1], c[2], c[3] = coef(0.40893), coef(0.40893), coef(0.18164)
    c[4], c[5], c[6], c[7] = coef(0.99975), coef(0.5), coef(0.5), coef(0.75)
    c[8], c[9], c[10] = coef(0.7), coef(-0.3), coef(0.25)
    c[11], c[12] = coef(-0.6), coef(0.9)
    m = [0] * 32
    m[0], m[1] = 0, 300                         # a 300-sample delay (left)
    m[2], m[3] = 310, 500                       # and 190 (right)
    m[4] = 0x3000
    return p, c, m


def rnd(seed):
    r = random.Random(seed)
    p = []
    for _ in range(128):
        w = r.getrandbits(64)
        for k in ("MRD", "MWT"):
            lsb, _n = MPRO[k]
            w &= ~(1 << lsb)
            if r.random() < 1 / 8:
                w |= 1 << lsb
        p.append(w)
    c = [r.getrandbits(16) for _ in range(64)]
    m = [r.getrandbits(16) for _ in range(32)]
    return p, c, m


def emit(out, name, prog):
    p, c, m = prog
    out.append(f"{name}_mpro:")
    for w in p:
        out.append("        dc.w    " + ",".join(f"${(w >> s) & 0xFFFF:04X}"
                                                 for s in (48, 32, 16, 0)))
    out.append(f"{name}_coef:")
    for i in range(0, 64, 8):
        out.append("        dc.w    " + ",".join(f"${v:04X}" for v in c[i:i + 8]))
    out.append(f"{name}_madrs:")
    for i in range(0, 32, 8):
        out.append("        dc.w    " + ",".join(f"${v:04X}" for v in m[i:i + 8]))


def main():
    out = ["; generated by sw/tools/scsp_dsp_prog.py: the DSP's test programs (our layout)"]
    emit(out, "dsp_echo", echo())
    for n in (1, 2, 3):
        emit(out, f"dsp_rnd{n}", rnd(0x5C5D0 + n))
    emit(out, "dsp_zero", ([0] * 128, [0] * 64, [0] * 32))
    open(sys.argv[1], "w").write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
