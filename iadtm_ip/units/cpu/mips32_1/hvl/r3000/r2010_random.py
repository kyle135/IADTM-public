#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Random FPA programs for mips32_1 with FPA_R2010 = 1 (make verilator_r2010_check).

Writes an assembly program of random R2010 operations, loads and FCSR writes. After each
operation the program compares FCSR and a hash of the registers it uses with the values
r3010_ref.R2010 gives, and whether the operation trapped. Half the program runs with the
FPA's interrupt enabled: its handler, like the SGI PROM's, saves, overwrites and restores
the registers, clears Cause and steps over the operation.

The expected values are also checked against the 4D/70 board model (ip4sim.py), whose FPU
passes the PROM's own test. The two differ in known ways that the PROM's test is not known to
settle: NaN operands, invalid operations on infinities, and Cause after MOV.
Those are not compared (the count is printed).
"""
import argparse
import pathlib
import random
import sys

UNITS = pathlib.Path(__file__).resolve().parents[4]
sys.path[:0] = [str(UNITS / d) for d in ('consoles/ps1/sw/tools', 'computer/sgi_iris_4d70/tools',
                                         'computer/sgi_iris_4d340/tools')]
import ip4sim                                                                     # noqa: E402
from r3010_ref import R2010, S, D, FMT_S, FMT_D, FMT_W, classify                  # noqa: E402

M32 = 0xFFFFFFFF
REGS = (0, 2, 4, 6)
HEAD = r"""
    .set noreorder
    .set noat
    .globl _start
_start:
    li    $t0, 0x20400000               // CU1, BEV
    mtc0  $t0, $12
    la    $s0, table
    move  $s1, $zero
    move  $s2, $zero
    lui   $s6, 0xA000
    b     body
    cfc1  $t0, $0
    .org  0x180                         // the FPA's interrupt
    cfc1  $s2, $31
    nop
    lui   $k0, 0x8000
    or    $s2, $s2, $k0                 // trapped
    .irp  r, 0,1,2,3,4,5,6,7
    swc1  $f\r, 0x100+4*\r($s6)
    .endr
    .irp  r, 0,1,2,3,4,5,6,7
    mtc1  $k0, $f\r
    .endr
    .irp  r, 0,1,2,3,4,5,6,7
    lwc1  $f\r, 0x100+4*\r($s6)
    .endr
    li    $k0, 0xFFFC0FFF
    and   $k0, $s2, $k0
    ctc1  $k0, $31                      // Cause cleared
    nop
    nop
    mfc0  $k1, $14
    nop
    addiu $k1, $k1, 4
    jr    $k1
    rfe
check:
    bnez  $s2, 1f
    addiu $s1, $s1, 1
    cfc1  $s2, $31
    nop
1:  lw    $t1, 0($s0)
    lw    $t2, 4($s0)
    bne   $s2, $t1, fail
    move  $t0, $zero
    .irp  r, 0,1,2,3,4,5,6,7
    mfc1  $t3, $f\r
    sll   $t4, $t0, 5
    addu  $t0, $t0, $t4
    addu  $t0, $t0, $t3
    .endr
    bne   $t0, $t2, fail
    addiu $s0, $s0, 8
    jr    $ra
    move  $s2, $zero
fail:
    lui   $t0, 0xBAD0
    or    $t0, $t0, $s1
    sw    $s2, 0x710($s6)
    sw    $t1, 0x714($s6)
1:  b     1b
    sw    $t0, 0x700($s6)
body:
    li    $t1, 0x200                    // FCR0: an R2010
    bne   $t0, $t1, fail
    ctc1  $zero, $31
"""


def value(rng):
    """A pair (low, high) that is mostly a normal number read as S and as D."""
    def word(e):
        return rng.getrandbits(1) << 31 | e << 23 | rng.choice((0, rng.getrandbits(23)))
    low = word(rng.choice((127, 128, 120, 135, 150, 200, 60)))
    high = rng.getrandbits(1) << 31 | rng.choice((1023, 1024, 1010, 1040, 1060, 1200)) << 20 | rng.getrandbits(20)
    k = rng.random()
    if k < .08:
        low = rng.choice((0, 0x80000000, 1, 0x7F800000, 0x7F7FFFFF, 0x00800000, 0x7F800001, 0x7FC00000))
    elif k < .14:
        low, high = rng.choice(((0, 0), (0, 0x80000000), (1, 0), (0, 0x7FF00000), (M32, 0x7FEFFFFF),
                                (0, 0x00100000), (1, 0x7FF00000), (0, 0x7FF80000)))
    return low, high


def operation(rng, fpa):
    last = fpa.last
    fs, ft, fd = (rng.choice(REGS) for _ in range(3))
    if last and rng.random() < .5:
        fs = last[1]                                        # read the latest result
    odd = [(r, fmt) for r in REGS for f, fmt in ((S, FMT_S), (D, FMT_D))
           if classify(fpa.get(f, r), f)[0] in ('denormal', 'snan')]
    if last and odd and rng.random() < .2:                  # a compare that traps leaves the latch
        fs, fmt = rng.choice(odd)
        return 0x44000030 | fmt << 21 | ft << 16 | fs << 11 | rng.randrange(16)
    k = rng.random()
    if k < .45:                                             # CVT.S.D, CVT.D.S
        fmt, fn = rng.choice(((FMT_D, 0x20), (FMT_S, 0x21)))
        ft = 0
    elif k < .60:
        fmt, fn = rng.choice((FMT_S, FMT_D)), rng.randrange(4)
    elif k < .70:
        fmt, fn, ft = rng.choice(((FMT_S, 0x24), (FMT_D, 0x24), (FMT_W, 0x20), (FMT_W, 0x21))) + (0,)
    elif k < .85:
        fmt, fn, ft = rng.choice((FMT_S, FMT_D)), rng.choice((5, 6, 7)), 0
        if rng.random() < .5:
            fd = fs
    elif k < .97:
        fmt, fn, fd = rng.choice((FMT_S, FMT_D)), 0x30 + rng.randrange(16), 0
    else:                                                   # an encoding the R2010 lacks
        fmt, fn = rng.choice((FMT_S, FMT_D)), rng.choice((4, 0x0C, 0x15))
    return 0x44000000 | fmt << 21 | ft << 16 | fs << 11 | fd << 6 | fn


class Board:
    """ip4sim's FPU alone."""

    def __init__(self):
        m = self.m = ip4sim.IP4.__new__(ip4sim.IP4)
        m.r, m.status, m.hw_ip, m.cur_pc = [0] * 32, 0, 0, 0
        m.fgr, m.fcr31, m.flatch = [0] * 32, 0, None

    def differs(self, ins, before, after):
        """Run ins from before's state. None: a known difference; else did it disagree?"""
        m = self.m
        m.fgr, m.fcr31 = list(before.fgr), before.fcsr
        fmt, fn = (ins >> 21) & 31, ins & 63
        ft, fs = (ins >> 16) & 31, (ins >> 11) & 31
        m.cop1(ins, 17, fmt, ft, fs)
        f = {FMT_S: S, FMT_D: D}.get(fmt)
        kinds = [classify(before.get(f, r), f)[0] for r in ((fs, ft) if fn < 4 or fn >= 0x30 else (fs,))] if f else []
        known = (fn == 6 or 'qnan' in kinds or 'snan' in kinds
                 or ('inf' in kinds and fn < 4) or kinds == ['zero', 'zero'] and fn == 3
                 or fn in (4, 0x0C, 0x15) or (fn in (5, 7) and 'denormal' in kinds))
        bad = (m.fcr31, m.fgr) != (after.fcsr, after.fgr)
        if known:
            to = {S: 16, D: 17, None: 20}
            m.flatch = after.last and (after.last[1], to[after.last[0]], *after.last[2])
            return None
        return bad


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=2000)
    ap.add_argument('out')
    args = ap.parse_args()
    rng = random.Random(args.seed)
    fpa, board = R2010(), Board()
    text, table = [HEAD], []
    latched = compared = traps = 0

    def load(r):
        for n, w in zip((r, r + 1), value(rng)):
            text.append(f"    li    $t0, {w:#x}\n    mtc1  $t0, $f{n}")
            fpa.fgr[n] = w
    for r in REGS:
        load(r)
    for i in range(args.count):
        irq = i >= args.count // 2
        if i == args.count // 2:
            text.append("    ctc1  $zero, $31\n    li    $t0, 0x20402001\n    mtc0  $t0, $12\n    nop\n    nop")
            fpa.ctc(31, 0)
        if rng.random() < .15:
            load(rng.choice(REGS))
        if rng.random() < .1:
            v = rng.choice((0, 0, rng.getrandbits(5) << 7, 0x800, 0x80)) | rng.getrandbits(2)
            text.append(f"    li    $t0, {v:#x}\n    ctc1  $t0, $31\n    nop")
            fpa.ctc(31, v)
        ins = operation(rng, fpa)
        before = R2010()
        before.fgr, before.fcsr, before.last = list(fpa.fgr), fpa.fcsr, fpa.last
        fpa.cop1(ins)
        plain = R2010()                                     # the same without the latch
        plain.fgr, plain.fcsr = list(before.fgr), before.fcsr
        plain.cop1(ins)
        latched += plain.fcsr != fpa.fcsr
        diff = board.differs(ins, before, fpa)
        if diff:
            sys.exit(f"operation {i} ({ins:08x}): r3010_ref {fpa.fcsr:08x}, ip4sim {board.m.fcr31:08x}")
        compared += diff is not None
        seen = fpa.fcsr
        if irq and fpa.line():
            traps += 1
            seen |= 0x80000000
            fpa.fcsr &= ~0x3F000
        h = 0
        for r in range(8):
            h = (h * 33 + fpa.fgr[r]) & M32
        table += [seen, h]
        text.append(f"    .word {ins:#x}\n    jal   check\n    nop")
    text.append("    li    $t0, 0x600D600D\n1:  b     1b\n    sw    $t0, 0x700($s6)\ntable:")
    text += [f"    .word {w:#x}" for w in table]
    pathlib.Path(args.out).write_text("\n".join(text) + "\n")
    print(f"r2010_random: seed {args.seed}, {args.count} operations, {latched} stopped by the latch, "
          f"{traps} traps taken, {compared} also match ip4sim")
    if not latched:
        sys.exit("no operation met the latch")


if __name__ == '__main__':
    main()
