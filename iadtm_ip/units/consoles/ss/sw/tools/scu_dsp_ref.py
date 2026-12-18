#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""SCU DSP reference model (Saturn Gate 4 step 5, doc/SS_GATE4.md).

Written only from Sega's SCU User's Manual (ST-97-R5): section 3.3 (the program control
port PPAF, PPD, PDA, PDD), chapter 4 (the block diagram, the instruction list, how jumps,
loops and DMA execute, and the instruction pages of 4.5), and the DSP assembler appendix
(whose sample programs fix the timing inside an instruction). Where the manual is
silent the choice is made here and listed in SS_GATE4.md, decision I.

One call of step() executes one instruction: one DSP cycle. Inside an instruction every
part (ALU, X-bus, Y-bus, D1-bus) reads the registers as they were before it; the ALU
result of the instruction is what MOV ALU,A and the D1 sources ALL and ALH carry in that
same instruction (the manual's sample 2b relies on both). Then all writes happen
together.

    scu_dsp_ref.py disasm WORD...      disassemble instruction words (hex)
    scu_dsp_ref.py run PROG.hex [--steps N] [--trace]
                                       run a program (one hex word a line, from 0)

The external bus (D0) is given as two functions, read(addr) -> 32 bits and
write(addr, value, size), byte addresses; the default is a sparse memory (self.ext).
"""

import argparse
import sys

M32 = 0xFFFF_FFFF
M48 = 0xFFFF_FFFF_FFFF


def sx(v, bits):
    """Sign-extend the low `bits` of v to a Python int."""
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


ALU_NAMES = {0x0: "NOP", 0x1: "AND", 0x2: "OR", 0x3: "XOR", 0x4: "ADD", 0x5: "SUB",
             0x6: "AD2", 0x8: "SR", 0x9: "RR", 0xA: "SL", 0xB: "RL", 0xF: "RL8"}
SRC_NAMES = ["M0", "M1", "M2", "M3", "MC0", "MC1", "MC2", "MC3"]
D1_SRC = {0: "M0", 1: "M1", 2: "M2", 3: "M3", 4: "MC0", 5: "MC1", 6: "MC2", 7: "MC3",
          9: "ALL", 10: "ALH"}
D1_DST = {0: "MC0", 1: "MC1", 2: "MC2", 3: "MC3", 4: "RX", 5: "PL", 6: "RA0", 7: "WA0",
          10: "LOP", 11: "TOP", 12: "CT0", 13: "CT1", 14: "CT2", 15: "CT3"}
MVI_DST = {0: "MC0", 1: "MC1", 2: "MC2", 3: "MC3", 4: "RX", 5: "PL", 6: "RA0", 7: "WA0",
           10: "LOP", 12: "PC"}
# conditions: bit 5 the sense, bits 3-0 the flags T0, C, S, Z
COND_NAMES = {0x21: "Z", 0x01: "NZ", 0x22: "S", 0x02: "NS", 0x24: "C", 0x04: "NC",
              0x28: "T0", 0x08: "NT0", 0x23: "ZS", 0x03: "NZS"}
DMA_ADD = [0, 1, 2, 4, 8, 16, 32, 64]


def disasm(w):
    """The manual's mnemonic for one instruction word."""
    w &= M32
    top = w >> 30
    if top == 0:                                    # arithmetic
        parts = []
        alu = (w >> 26) & 0xF
        if alu:
            parts.append(ALU_NAMES.get(alu, f"ALU?{alu:X}"))
        s = (w >> 20) & 7
        if (w >> 25) & 1:
            parts.append(f"MOV {SRC_NAMES[s]},X")
        p = (w >> 23) & 3
        if p == 2:
            parts.append("MOV MUL,P")
        elif p == 3:
            parts.append(f"MOV {SRC_NAMES[s]},P")
        s = (w >> 14) & 7
        if (w >> 19) & 1:
            parts.append(f"MOV {SRC_NAMES[s]},Y")
        a = (w >> 17) & 3
        if a == 1:
            parts.append("CLR A")
        elif a == 2:
            parts.append("MOV ALU,A")
        elif a == 3:
            parts.append(f"MOV {SRC_NAMES[s]},A")
        d1 = (w >> 12) & 3
        d = (w >> 8) & 0xF
        if d1 == 1:
            parts.append(f"MOV #{sx(w, 8)},{D1_DST.get(d, f'D?{d}')}")
        elif d1 == 3:
            parts.append(f"MOV {D1_SRC.get(w & 0xF, f'S?{w & 0xF}')},{D1_DST.get(d, f'D?{d}')}")
        return " ".join(parts) if parts else "NOP"
    if top == 2:                                    # MVI
        d = MVI_DST.get((w >> 26) & 0xF, f"D?{(w >> 26) & 0xF}")
        if (w >> 25) & 1:
            c = COND_NAMES.get((w >> 19) & 0x3F, f"C?{(w >> 19) & 0x3F:02X}")
            return f"MVI #{sx(w, 19)},{d},{c}"
        return f"MVI #{sx(w, 25)},{d}"
    op = (w >> 28) & 0xF
    if op == 0xC:                                   # DMA
        h = "DMAH" if (w >> 14) & 1 else "DMA"
        add = DMA_ADD[(w >> 15) & 7]
        ram = (w >> 8) & 7
        rname = "PR" if ram == 4 else (f"M{ram}" if ram < 4 else f"R?{ram}")
        cnt = SRC_NAMES[w & 7] if (w >> 13) & 1 else f"#{w & 0xFF}"
        if (w >> 12) & 1:
            return f"{h}{add} {rname},D0,{cnt}"
        return f"{h}{add} D0,{rname},{cnt}"
    if op == 0xD:                                   # JMP
        if (w >> 25) & 1:
            c = COND_NAMES.get((w >> 19) & 0x3F, f"C?{(w >> 19) & 0x3F:02X}")
            return f"JMP {c},{w & 0xFF}"
        return f"JMP {w & 0xFF}"
    if op == 0xE:
        return "LPS" if (w >> 27) & 1 else "BTM"
    return "ENDI" if (w >> 27) & 1 else "END"


class Dsp:
    """The DSP's state and one-instruction step."""

    def __init__(self, read=None, write=None):
        self.prg = [0] * 256
        self.md = [[0] * 64 for _ in range(4)]
        self.ext = {}                       # default external memory: byte address -> byte
        self.read = read or self._ext_read
        self.write = write or self._ext_write
        self.reset()

    # -- the default external bus -------------------------------------------------------
    def _ext_read(self, a):
        return int.from_bytes(bytes(self.ext.get(a + k, 0) for k in range(4)), "big")

    def _ext_write(self, a, v, size):
        for k in range(size):
            self.ext[a + k] = (v >> (8 * (size - 1 - k))) & 0xFF

    def reset(self):
        self.pc = 0             # the next instruction to fetch (P7-0 of PPAF)
        self.top = 0
        self.lop = 0            # 12 bits
        self.ct = [0, 0, 0, 0]  # 6 bits each
        self.rx = self.ry = 0
        self.ph = self.pl = 0   # 16 and 32 bits
        self.ach = self.acl = 0
        self.ra0 = self.wa0 = 0  # longword addresses
        self.tn0 = 0
        self.s = self.z = self.c = self.v = 0
        self.e = 0              # end interrupt flag (ENDI)
        self.t0 = 0             # D0 DMA running
        self.ex = 0             # running
        self.jump = None        # a jump taken: its target, after the next instruction
        self.lps = False        # LPS: the next instruction repeats
        self.end_irq = 0        # pulses for the SCU (IST bit 5)
        self.pda = 0            # PDA: the CPU's data RAM address
        self.cycles = 0

    # -- the CPU's ports (manual 3.3) ---------------------------------------------------
    def ppaf_read(self):
        v = ((self.t0 << 23) | (self.s << 22) | (self.z << 21) | (self.c << 20) |
             (self.v << 19) | (self.e << 18) | (self.ex << 16) | self.pc)
        self.v = 0              # reading clears V and E
        self.e = 0
        return v

    def ppaf_write(self, v):
        if (v >> 15) & 1 and not self.ex:          # LE: the program RAM address to PC
            self.pc = v & 0xFF
            self.jump = None
        if (v >> 16) & 1:
            self.ex = 1
        else:
            self.ex = 0                             # a write of EX 0 stops it

    def ppd_write(self, v):
        if not self.ex:
            self.prg[self.pc] = v & M32
            self.pc = (self.pc + 1) & 0xFF

    def pda_write(self, v):
        if not self.ex:
            self.pda = v & 0xFF                     # RA7-6 the RAM, RA5-0 the address

    def pdd_read(self):
        v = self.md[(self.pda >> 6) & 3][self.pda & 0x3F]
        self.pda = (self.pda & 0xC0) | ((self.pda + 1) & 0x3F)
        return v

    def pdd_write(self, v):
        if not self.ex:
            self.md[(self.pda >> 6) & 3][self.pda & 0x3F] = v & M32
            self.pda = (self.pda & 0xC0) | ((self.pda + 1) & 0x3F)

    # -- one instruction ----------------------------------------------------------------
    def alu(self, op):
        """(result as ACH:ACL, flags dict or None) for this instruction's ALU op."""
        ac = ((self.ach << 32) | self.acl) & M48
        acl, pl = self.acl, self.pl
        if op == 0x0:
            return ac, None
        hi = self.ach << 32
        if op in (0x1, 0x2, 0x3):
            r = {1: acl & pl, 2: acl | pl, 3: acl ^ pl}[op]
            return hi | r, dict(s=r >> 31, z=int(r == 0), c=0)
        if op == 0x4:
            r = acl + pl
            sr = sx(acl, 32) + sx(pl, 32)
            return hi | (r & M32), dict(s=(r >> 31) & 1, z=int(r & M32 == 0), c=r >> 32,
                                        v=int(sr != sx(r, 32)))
        if op == 0x5:
            r = (acl - pl) & ((1 << 33) - 1)
            sr = sx(acl, 32) - sx(pl, 32)
            return hi | (r & M32), dict(s=(r >> 31) & 1, z=int(r & M32 == 0),
                                        c=int(pl > acl), v=int(sr != sx(r, 32)))
        if op == 0x6:
            p = ((self.ph << 32) | self.pl) & M48
            r = ac + p
            sr = sx(ac, 48) + sx(p, 48)
            return r & M48, dict(s=(r >> 47) & 1, z=int(r & M48 == 0), c=r >> 48,
                                 v=int(sr != sx(r, 48)))
        if op == 0x8:                                   # SR: arithmetic
            r = (acl >> 1) | (acl & 0x8000_0000)
            return hi | r, dict(s=r >> 31, z=int(r == 0), c=acl & 1)
        if op == 0x9:                                   # RR
            r = (acl >> 1) | ((acl & 1) << 31)
            return hi | r, dict(s=r >> 31, z=int(r == 0), c=acl & 1)
        if op == 0xA:                                   # SL
            r = (acl << 1) & M32
            return hi | r, dict(s=r >> 31, z=int(r == 0), c=acl >> 31)
        if op == 0xB:                                   # RL
            r = ((acl << 1) | (acl >> 31)) & M32
            return hi | r, dict(s=r >> 31, z=int(r == 0), c=acl >> 31)
        if op == 0xF:                                   # RL8
            r = ((acl << 8) | (acl >> 24)) & M32
            return hi | r, dict(s=r >> 31, z=int(r == 0), c=(acl >> 24) & 1)
        return ac, None                                 # unlisted codes: as NOP

    def cond(self, c):
        flags = ((self.t0 << 3) | (self.c << 2) | (self.s << 1) | self.z) & c & 0xF
        return flags != 0 if (c >> 5) & 1 else flags == 0

    def step(self):
        """Execute one instruction if running. Returns the word executed, or None."""
        self.end_irq = 0
        if not self.ex:
            return None
        w = self.prg[self.pc]
        here = self.pc
        repeat = self.lps
        self.lps = False
        if repeat and self.lop != 0:
            self.lop = (self.lop - 1) & 0xFFF
            self.lps = True                         # the same instruction again
        else:
            self.pc = (self.pc + 1) & 0xFF
        jump_now, self.jump = self.jump, None       # a delayed jump lands after this one
        self.cycles += 1
        self.execute(w, here)
        if jump_now is not None and self.jump is None:
            self.pc = jump_now
        return w

    def execute(self, w, here):
        top = w >> 30
        if top == 0:
            self.exec_arith(w)
        elif top == 2:
            self.exec_mvi(w)
        else:
            op = (w >> 28) & 0xF
            if op == 0xC:
                self.exec_dma(w)
            elif op == 0xD:
                if not (w >> 25) & 1 or self.cond((w >> 19) & 0x3F):
                    self.jump = w & 0xFF
            elif op == 0xE:
                if (w >> 27) & 1:                   # LPS
                    self.lps = True
                elif self.lop != 0:                 # BTM
                    self.lop = (self.lop - 1) & 0xFFF
                    self.jump = self.top
            elif op == 0xF:                         # END, ENDI
                self.ex = 0
                if (w >> 27) & 1:
                    self.e = 1
                    self.end_irq = 1

    def exec_arith(self, w):
        inc = [False] * 4
        rd = {}

        def ram(code):                              # read M0-3 / MC0-3 (old CT)
            n = code & 3
            if code & 4:
                inc[n] = True
            return self.md[n][self.ct[n]]

        alu_r, flags = self.alu((w >> 26) & 0xF)
        # X-bus
        if (w >> 25) & 1:
            rd["rx"] = ram((w >> 20) & 7)
        p = (w >> 23) & 3
        if p == 2:
            prod = (sx(self.rx, 32) * sx(self.ry, 32)) & M48
            rd["p"] = prod
        elif p == 3:
            v = ram((w >> 20) & 7)
            rd["p"] = sx(v, 32) & M48
        # Y-bus
        if (w >> 19) & 1:
            rd["ry"] = ram((w >> 14) & 7)
        a = (w >> 17) & 3
        if a == 1:
            rd["a"] = 0
        elif a == 2:
            rd["a"] = alu_r
        elif a == 3:
            rd["a"] = sx(ram((w >> 14) & 7), 32) & M48
        # D1-bus
        d1 = (w >> 12) & 3
        d1v = None
        if d1 == 1:
            d1v = sx(w, 8) & M32
        elif d1 == 3:
            s = w & 0xF
            if s < 8:
                d1v = ram(s)
            elif s == 9:
                d1v = alu_r & M32
            elif s == 10:
                d1v = (alu_r >> 16) & M32
            else:
                d1v = 0
        # writes
        if flags:
            self.s, self.z, self.c = flags["s"], flags["z"], flags["c"]
            if flags.get("v"):
                self.v = 1
        if "rx" in rd:
            self.rx = rd["rx"]
        if "ry" in rd:
            self.ry = rd["ry"]
        if "p" in rd:
            self.ph, self.pl = (rd["p"] >> 32) & 0xFFFF, rd["p"] & M32
        if "a" in rd:
            self.ach, self.acl = (rd["a"] >> 32) & 0xFFFF, rd["a"] & M32
        ct_set = {}
        if d1v is not None:
            d = (w >> 8) & 0xF
            if d < 4:
                self.md[d][self.ct[d]] = d1v
                inc[d] = True
            else:
                self.write_reg(d, d1v, ct_set)
        for n in range(4):
            if inc[n]:
                self.ct[n] = (self.ct[n] + 1) & 0x3F
        for n, v in ct_set.items():                 # a CT written wins over its increment
            self.ct[n] = v

    def write_reg(self, d, v, ct_set):
        if d == 4:
            self.rx = v
        elif d == 5:
            self.pl = v                             # PH kept (decision I)
        elif d == 6:
            self.ra0 = v
        elif d == 7:
            self.wa0 = v
        elif d == 10:
            self.lop = v & 0xFFF
        elif d == 11:
            self.top = v & 0xFF
        elif 12 <= d <= 15:
            ct_set[d - 12] = v & 0x3F

    def exec_mvi(self, w):
        d = (w >> 26) & 0xF
        if (w >> 25) & 1:
            if not self.cond((w >> 19) & 0x3F):
                return
            v = sx(w, 19) & M32
        else:
            v = sx(w, 25) & M32
        if d < 4:
            self.md[d][self.ct[d]] = v
            self.ct[d] = (self.ct[d] + 1) & 0x3F
        elif d == 12:                               # PC: TOP takes the return address
            self.top = self.pc
            self.jump = v & 0xFF
        else:
            ct_set = {}
            self.write_reg(d, v, ct_set)

    def exec_dma(self, w):
        """A D0 DMA, done whole within the instruction (decision I): T0 reads 0 after."""
        hold = (w >> 14) & 1
        to_d0 = (w >> 12) & 1
        ram = (w >> 8) & 7
        add = DMA_ADD[(w >> 15) & 7]
        if not to_d0:
            add = add and 1                         # reads: 0 or 1 longword (bit 15)
        if (w >> 13) & 1:
            code = w & 7
            n = code & 3
            count = self.md[n][self.ct[n]]
            if code & 4:
                self.ct[n] = (self.ct[n] + 1) & 0x3F
        else:
            count = w & 0xFF
        count &= 0xFF
        if count == 0:
            count = 256                             # decision I
        ra0, wa0 = self.ra0, self.wa0
        prg_adr = 0
        for _ in range(count):
            if to_d0:
                a = (self.wa0 << 2) & 0x07FF_FFFF
                v = self.md[ram & 3][self.ct[ram & 3]]
                self.ct[ram & 3] = (self.ct[ram & 3] + 1) & 0x3F
                if 0x05A0_0000 <= a < 0x05FC_0000:  # the B-bus: two 16-bit halves
                    self.write(a, v >> 16, 2)
                    self.write((a + 2 * add) & 0x07FF_FFFF, v & 0xFFFF, 2)
                else:
                    self.write(a, v, 4)
                self.wa0 = (self.wa0 + add) & M32
            else:
                a = (self.ra0 << 2) & 0x07FF_FFFF
                v = self.read(a) & M32
                if ram == 4:                        # program RAM, from 0 (decision I)
                    self.prg[prg_adr] = v
                    prg_adr = (prg_adr + 1) & 0xFF
                else:
                    self.md[ram & 3][self.ct[ram & 3]] = v
                    self.ct[ram & 3] = (self.ct[ram & 3] + 1) & 0x3F
                self.ra0 = (self.ra0 + add) & M32
        self.tn0 = 0
        if hold:
            self.ra0, self.wa0, self.tn0 = ra0, wa0, count

    # -- helpers for benches and tests -------------------------------------------------
    def load(self, words, at=0):
        for i, v in enumerate(words):
            self.prg[(at + i) & 0xFF] = v & M32

    def start(self, pc=0):
        self.pc = pc & 0xFF
        self.jump = None
        self.lps = False
        self.ex = 1

    def run(self, limit=100000, trace=None):
        n = 0
        while self.ex and n < limit:
            pc = self.pc
            w = self.step()
            if trace:
                trace(pc, w, self)
            n += 1
        return n

    def regs(self):
        return dict(pc=self.pc, top=self.top, lop=self.lop, ct=list(self.ct), rx=self.rx,
                    ry=self.ry, ph=self.ph, pl=self.pl, ach=self.ach, acl=self.acl,
                    ra0=self.ra0, wa0=self.wa0, tn0=self.tn0, s=self.s, z=self.z,
                    c=self.c, v=self.v, e=self.e, t0=self.t0, ex=self.ex)

    def state_line(self):
        r = self.regs()
        return (f"pc {r['pc']:02x} top {r['top']:02x} lop {r['lop']:03x} "
                f"ct {' '.join(f'{c:02x}' for c in r['ct'])} rx {r['rx']:08x} "
                f"ry {r['ry']:08x} p {r['ph']:04x}{r['pl']:08x} a {r['ach']:04x}{r['acl']:08x} "
                f"ra0 {r['ra0']:08x} wa0 {r['wa0']:08x} szcv {r['s']}{r['z']}{r['c']}{r['v']}")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    d = sub.add_parser("disasm")
    d.add_argument("words", nargs="+")
    r = sub.add_parser("run")
    r.add_argument("prog")
    r.add_argument("--steps", type=int, default=100000)
    r.add_argument("--trace", action="store_true")
    a = ap.parse_args()
    if a.cmd == "disasm":
        for t in a.words:
            print(f"{int(t, 16):08x}  {disasm(int(t, 16))}")
        return 0
    dsp = Dsp()
    with open(a.prog, encoding="ascii") as f:
        dsp.load([int(t, 16) for t in f.read().split()])
    dsp.start(0)

    def tr(pc, w, s):
        print(f"{pc:02x} {w:08x} {disasm(w):40s} {s.state_line()}")
    n = dsp.run(a.steps, tr if a.trace else None)
    print(f"{n} instructions; {dsp.state_line()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
