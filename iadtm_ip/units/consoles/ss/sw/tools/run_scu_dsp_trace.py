#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the SCU DSP trace suite (Saturn Gate 4 step 6, doc/SS_GATE4.md).

Every program runs on the RTL bench (hvl/ss_scu_dsp_tb.sv, hdl/ss_scu_dsp.sv) and on
the reference model (scu_dsp_ref.py) driven the same way: loaded through the CPU's
ports (PPAF, PPD, PDA, PDD), started with PPAF, CPU reads of PPAF and PDD at given
instruction counts, stopped at the end or after --length instructions, and read back.
After every instruction the registers, every data and program RAM word that changed
and every external write must match line for line; so must the reads.

Programs:
  directed   the manual's samples 1, 2a, 2b and 3 (as scu_dsp_ref_test.py runs them),
             and directed programs below for the D0 DMA (every add value, the B-bus's
             two halves, DMAH, the count from a RAM, into the program RAM), loops,
             delayed jumps and the end flag
  random     --seeds N-M: constrained-random programs, data RAMs and CPU events

    run_scu_dsp_trace.py --sim obj/Vss_scu_dsp_tb --build DIR [--seeds 1-300]
                         [--length 1500] [--ce-gap N] [--lat N]
"""

import argparse
import os
import random
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scu_dsp_asm import assemble  # noqa: E402
from scu_dsp_ref import Dsp, disasm  # noqa: E402
import scu_dsp_ref_test as T  # noqa: E402

M32 = 0xFFFF_FFFF


def ext_byte(a):
    """A byte never written: made from its address (as the bench's rd8)."""
    return (((a * 0x9E37_79B1) & M32) >> 13) & 0xFF


class Ext:
    """The external memory the model sees, and its write log."""

    def __init__(self, init):
        self.mem = {}
        self.log = []
        for a, v in init:
            self.put(a, v, 4)

    def put(self, a, v, size):
        for k in range(size):
            self.mem[(a + k) & 0x07FF_FFFF] = (v >> (8 * (size - 1 - k))) & 0xFF

    def read(self, a):
        return int.from_bytes(bytes(self.mem.get(a + k, ext_byte(a + k)) for k in range(4)),
                              "big")

    def write(self, a, v, size):
        self.log.append(f"x {a:07x} {size} {v:08x}")
        self.put(a, v, size)


def state_line(d):
    j = "--" if d.jump is None else f"{d.jump:02x}"
    return (f"t {d.pc:02x} {d.top:02x} {d.lop:03x} "
            f"{' '.join(f'{c:02x}' for c in d.ct)} {d.rx:08x} {d.ry:08x} "
            f"{d.ph:04x}{d.pl:08x} {d.ach:04x}{d.acl:08x} {d.ra0:08x} {d.wa0:08x} "
            f"{d.tn0:03x} {d.s}{d.z}{d.c}{d.v} {d.e}{d.t0}{d.ex} {int(d.lps)} {j}")


def model_trace(p):
    """The trace the bench must print for program p, from the reference model."""
    ext = Ext(p["ext"])
    d = Dsp(read=ext.read, write=ext.write)
    out = []
    d.ppaf_write(0x8000)
    for w in p["prg"]:
        d.ppd_write(w)
    for n in range(4):
        d.pda_write(n << 6)
        for a in range(64):
            d.pdd_write(p["md"][64 * n + a])
    d.ppaf_write(0x1_8000 | p["start"])
    events = sorted(p["events"])
    count = 0
    while True:
        if not d.ex or count >= p["limit"]:
            break
        while events and events[0][0] <= count:
            _, kind = events.pop(0)
            out.append(f"a {d.ppaf_read():08x}" if kind == 1 else f"d {d.pdd_read():08x}")
        md0 = [list(m) for m in d.md]
        prg0 = list(d.prg)
        ext.log = []
        d.step()
        count += 1
        out += ext.log
        out.append(state_line(d))
        for n in range(4):
            for a in range(64):
                if d.md[n][a] != md0[n][a]:
                    out.append(f"m {n} {a:02x} {d.md[n][a]:08x}")
        for a in range(256):
            if d.prg[a] != prg0[a]:
                out.append(f"p {a:02x} {d.prg[a]:08x}")
    if d.ex:
        d.ppaf_write(0)
    out.append(f"f {d.ppaf_read():08x}")
    out.append(f"f {d.ppaf_read():08x}")
    for n in range(4):
        d.pda_write(n << 6)
        for a in range(64):
            out.append(f"r {n} {a:02x} {d.pdd_read():08x}")
    out.append(f"end {count}")
    return out


def write_stim(p, path):
    with open(path, "w", encoding="ascii") as f:
        f.write(f"{p['start']:x} {p['limit']:x}\n")
        f.write("\n".join(f"{w & M32:08x}" for w in p["prg"]) + "\n")
        f.write("\n".join(f"{w & M32:08x}" for w in p["md"]) + "\n")
        f.write(f"{len(p['events']):x}\n")
        f.write("".join(f"{k:x} {t:x}\n" for k, t in p["events"]))
        f.write(f"{len(p['ext']):x}\n")
        f.write("".join(f"{a:x} {v & M32:x}\n" for a, v in p["ext"]))


def program(prg, md=None, ext=(), events=(), start=0, limit=20000):
    prg = list(prg) + [0] * (256 - len(prg))
    md = list(md) if md else [0] * 256
    return dict(prg=prg, md=md, ext=list(ext), events=list(events), start=start,
                limit=limit)


# ---------------------------------------------------------------------------------------
# Directed programs
# ---------------------------------------------------------------------------------------
DMA_SRC = """
        MVI #$6000100>>2,RA0
        MOV #5,CT1
        DMA D0,M1,#3
        MOV #0,CT2
        DMA0 D0,M2,#2
        MVI #$6000200>>2,WA0
        MOV #0,CT0
        DMA2 M0,D0,#3
        MOV #3,CT0
        DMAH1 M0,D0,#1
        MVI #$5C00000>>2,WA0
        MOV #0,CT3
        DMA1 M3,D0,#4
        DMA0 M3,D0,#2
        DMA2 M3,D0,#2
        DMA64 M3,D0,#2
        DMAH4 M3,D0,#3
        MVI #$25FFFF8>>2,WA0
        DMA1 M1,D0,#4
        MOV #0,CT2
        MVI #$2000000>>2,RA0
        DMA D0,M2,MC1
        DMA D0,M2,M1
        DMAH D0,M0,#0
        MVI #$6000300>>2,RA0
        DMA D0,PR,#8
        END
"""

# AD2's flags at 48 bits: P = $7FFFFF squared, added until A overflows, then back
AD2_SRC = """
        MVI #$7FFFFF,RX
        MOV #0,CT0
        MVI #$7FFFFF,MC0
        MOV #0,CT0
        MOV M0,Y
        MOV MUL,P
        CLR A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        MVI #-1,RX
        MOV MUL,P
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        MOV #-1,PL
        ADD MOV ALU,A
        SUB MOV ALU,A
        AD2 MOV ALU,A
        END
"""

LOOP_SRC = """
        MOV #3,LOP
        LPS
        MOV #1,MC0
        MVI #5,LOP
        MOV #BODY,TOP
BODY:   MOV #2,MC1
        BTM
        MOV #3,MC2
        JMP SKIP
        MOV #4,MC3
        MOV #5,MC3
SKIP:   MVI #SUB,PC
        MOV #6,MC3
        CLR A
        JMP DONE
        NOP
SUB:    MOV #7,PL
        AD2 MOV ALU,A
        MOV #0,LOP
        MOV ALL,MC0
        JMP NZ,DONE
        MOV ALH,MC0
DONE:   MOV #$7F,PL
        MVI #$7FFFFF,RX
        MOV #0,CT3
        MOV #$40,MC3
        MOV #0,CT3
        MOV M3,Y
        MOV MUL,P
        MOV #-1,PL
        ADD MOV ALU,A
        ADD MOV ALU,A
        SUB MOV ALU,A
        ENDI
"""


def directed():
    progs = []

    def md_of(setup):
        d = Dsp()
        if setup:
            setup(d)
        return [v for m in d.md for v in m], sorted(
            (a, int.from_bytes(bytes(d.ext.get(a + k, 0) for k in range(4)), "big"))
            for a in {a & ~3 for a in d.ext})

    md1, _ = md_of(lambda d: d.md[0].__setitem__(slice(0, 64), [0x1000 + i for i in range(64)]))
    progs.append(("sample1", program(assemble(T.SAMPLE1), md1)))
    progs.append(("sample2a", program(assemble(T.SAMPLE2A))))
    progs.append(("sample2b", program(assemble(T.SAMPLE2B))))
    m = [[3, -5, 7, 100], [11, 13, -17, -200], [19, 23, 29, 300]]

    def s3(d):
        for i, v in enumerate((4, -6, 9, 0x7777)):
            d._ext_write(0x10000 + 4 * i, v & M32, 4)
        for r in range(3):
            for c in range(4):
                d.md[2][4 * r + c] = m[r][c] & M32
    md3, ext3 = md_of(s3)
    progs.append(("sample3", program(assemble(T.SAMPLE3), md3, ext3)))
    rnd = random.Random(7)
    mdr = [rnd.getrandbits(32) for _ in range(256)]
    for i in range(0, 256, 9):
        mdr[i] = rnd.randrange(1, 12)                       # small counts in each RAM
    progs.append(("dma", program(assemble(DMA_SRC), mdr,
                                 [(0x600_0300 + 4 * i, 0xD000_0000 | i) for i in range(8)])))
    progs.append(("ad2", program(assemble(AD2_SRC), events=[(k, 1) for k in range(30)])))
    progs.append(("loops", program(assemble(LOOP_SRC), mdr,
                                   events=[(3, 1), (9, 2), (20, 1), (30, 1)])))
    return progs


# ---------------------------------------------------------------------------------------
# Random programs
# ---------------------------------------------------------------------------------------
ADDRS = [(0x600_0000, 0x10_0000), (0x5A0_0000, 0x8_0000), (0x5C0_0000, 0x8_0000),
         (0x5E0_0000, 0x10_0000), (0x200_0000, 0x10_0000), (0x0, 0x1000),
         (0x5FB_FF00, 0x100)]
CONDS = [0x21, 0x01, 0x22, 0x02, 0x24, 0x04, 0x28, 0x08, 0x23, 0x03]


def rand_ins(r, n):
    k = r.random()
    if k < 0.52:                                            # arithmetic
        w = r.getrandbits(30)
        if r.random() < 0.3:                                # a common D1 shape
            w = (w & ~0x3000) | (r.choice((1, 3)) << 12)
        return w
    if k < 0.66:                                            # MVI
        d = r.choice((0, 1, 2, 3, 4, 5, 6, 7, 6, 7, 10, 11, 12, 8, 13))
        if d in (6, 7) and r.random() < 0.8:
            base, size = r.choice(ADDRS)
            imm = ((base + r.randrange(size)) >> 2) & 0x1FF_FFFF
        elif d == 12:
            imm = r.randrange(n)
        elif d == 10:
            imm = r.randrange(0, 12)
        else:
            imm = r.getrandbits(25)
        if r.random() < 0.3:
            c = r.choice(CONDS) if r.random() < 0.9 else r.getrandbits(6)
            return (2 << 30) | (d << 26) | (1 << 25) | (c << 19) | (imm & 0x7_FFFF)
        return (2 << 30) | (d << 26) | (imm & 0x1FF_FFFF)
    if k < 0.76:                                            # DMA
        w = (0xC << 28) | (r.getrandbits(3) << 15) | (r.getrandbits(1) << 14) \
            | (r.getrandbits(1) << 12) | (r.getrandbits(3) << 8)
        if r.random() < 0.25:
            return w | (1 << 13) | r.getrandbits(3)
        return w | (r.randrange(1, 17) if r.random() < 0.95 else r.choice((0, 255)))
    if k < 0.88:                                            # JMP
        t = r.randrange(n)
        if r.random() < 0.6:
            c = r.choice(CONDS) if r.random() < 0.9 else r.getrandbits(6)
            return (0xD << 28) | (1 << 25) | (c << 19) | t
        return (0xD << 28) | t
    if k < 0.97:                                            # LPS, BTM
        return (0xE << 28) | (r.getrandbits(1) << 27)
    if k < 0.996:                                           # bits 31-30 = 01
        return (1 << 30) | r.getrandbits(30)
    return (0xF << 28) | (r.getrandbits(1) << 27)           # END, ENDI


def random_program(seed, length):
    r = random.Random(seed)
    n = r.choice((16, 32, 64, 128, 256))
    prg = [rand_ins(r, n) for _ in range(n)] + [r.getrandbits(32) for _ in range(256 - n)]
    md = [r.getrandbits(32) if r.random() < 0.7 else r.randrange(0, 20) for _ in range(256)]
    events = sorted((r.randrange(0, length), r.choice((1, 2))) for _ in range(r.randrange(0, 30)))
    return program(prg, md, events=events, start=r.randrange(n) if r.random() < 0.2 else 0,
                   limit=length)


# ---------------------------------------------------------------------------------------
def run_one(name, p, a):
    stim = os.path.join(a.build, f"{name}.stim")
    write_stim(p, stim)
    seed = sum(map(ord, name)) % 1000 + 1
    cmd = [a.sim, f"+STIM={stim}", f"+CE_GAP={a.ce_gap}", f"+LAT={a.lat}",
           f"+verilator+seed+{seed}"]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    got = [ln for ln in res.stdout.splitlines() if ln[:2] in ("x ", "t ", "m ", "p ", "a ",
                                                             "d ", "f ", "r ") or
           ln.startswith("end ")]
    want = model_trace(p)
    if got == want:
        return None
    for i, (g, w) in enumerate(zip(got, want)):
        if g != w:
            break
    else:
        i = min(len(got), len(want))
    ctx = [f"  {name}: traces differ at line {i + 1} (rtl {len(got)} lines, model {len(want)})"]
    for j in range(max(0, i - 6), min(i + 3, max(len(got), len(want)))):
        ctx.append(f"    rtl   {got[j] if j < len(got) else '<none>'}")
        ctx.append(f"    model {want[j] if j < len(want) else '<none>'}")
    ts = [ln for ln in want[:i] if ln.startswith("t ")]
    if ts:
        pc = int(ts[-1].split()[1], 16)
        ctx.append(f"    next instruction at {pc:02x}: {p['prg'][pc]:08x} {disasm(p['prg'][pc])}")
    if res.returncode:
        ctx.append(f"    sim rc {res.returncode}: {res.stderr.strip()[-400:]}")
    return "\n".join(ctx)


def seeds(spec):
    out = []
    for part in spec.split(","):
        if "-" in part:
            lo, hi = part.split("-")
            out += range(int(lo), int(hi) + 1)
        elif part:
            out.append(int(part))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sim", required=True)
    ap.add_argument("--build", required=True)
    ap.add_argument("--seeds", default="1-300")
    ap.add_argument("--length", type=int, default=1500)
    ap.add_argument("--ce-gap", type=int, default=0)
    ap.add_argument("--lat", type=int, default=0)
    a = ap.parse_args()
    os.makedirs(a.build, exist_ok=True)
    progs = directed() + [(f"seed{s}", random_program(s, a.length)) for s in seeds(a.seeds)]
    fails = 0
    runs = 0
    for name, p in progs:
        err = run_one(name, p, a)
        runs += 1
        if err:
            fails += 1
            print(err)
            if fails >= 5:
                print("  (stopped after 5 programs that differ)")
                break
    print(f"scu_dsp_trace: {runs - fails}/{runs} programs match "
          f"(ce-gap {a.ce_gap}, lat {a.lat}, length {a.length})")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
