#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Random programs for the IP4 board, as a PROM image, for `make trace_check`.

usage: trace_random.py --seed N --blocks N --out prom.bin

The program sets up the TLB and two timers, then runs random blocks, from kseg1 (uncached)
and kseg0 (cached): integer arithmetic, multiply and divide, loads and stores of every size
and offset (cached, uncached and through the TLB, over addresses that share data cache
lines), branches, jumps and short loops, FPU moves and arithmetic, isolated cache accesses,
and faults of every kind, in delay slots too, with timer and software interrupts arriving
throughout. It ends in a branch to itself. tools/ip4_trace.py compares the trace.

What the R2000 leaves undefined is avoided: reading a register in its load delay slot, HI
and LO just after a move from them, division by zero, and two TLB entries for one page.
"""
import argparse, random

GP = list(range(2, 26))                 # 1 is for addresses, 24 and 25 for loads in delay slots
RAM0, RAM1, LOOP = 28, 29, 30           # kseg0 and kseg1 base of the data, a loop's count
SR_RUN = 0x20405301                     # CU1, BEV, timers and software interrupts, IEc
K0, K1 = 26, 27


def r(fn, rs=0, rt=0, rd=0, sa=0):
    return rs << 21 | rt << 16 | rd << 11 | sa << 6 | fn


def i(op, rs, rt, imm):
    return op << 26 | rs << 21 | rt << 16 | (imm & 0xFFFF)


NOP = 0
LUI, ORI, ADDIU = (lambda rt, v: i(15, 0, rt, v)), (lambda rt, rs, v: i(13, rs, rt, v)), (lambda rt, rs, v: i(9, rs, rt, v))
MTC0 = lambda rt, rd: 0x40800000 | rt << 16 | rd << 11
MFC0 = lambda rt, rd: 0x40000000 | rt << 16 | rd << 11
TLBWI, TLBWR, TLBP, TLBR, RFE = 0x42000002, 0x42000006, 0x42000008, 0x42000001, 0x42000010


class Gen:
    def __init__(self, seed, blocks):
        self.g = random.Random(seed)
        self.w, self.fix, self.labels = [], [], {}
        self.bad = set()                # registers in their load delay slot
        self.seg = 0xBFC00000
        self.fresh = 0x01000            # next page number for TLBWR
        self.pages = []
        self.loop = False
        self.build(blocks)

    # ---- output
    def e(self, *words):
        self.w += words
        self.bad = set()

    def li(self, rt, v):
        self.e(LUI(rt, v >> 16), ORI(rt, rt, v))

    def label(self, n):
        self.labels[n] = len(self.w)
        self.bad |= {24, 25}

    def branch(self, word, n, kind='b'):
        self.fix.append((len(self.w), n, kind, self.seg))
        self.w.append(word)

    def src(self):
        while True:
            x = self.g.choice(GP + [0, 31])
            if x not in self.bad:
                return x

    # ---- single instructions
    def alu(self):
        g = self.g
        a, b, d = self.src(), self.src(), g.choice(GP)
        k = g.random()
        if k < 0.5:
            fn = g.choice([0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2A, 0x2B, 4, 6, 7])
            self.e(r(fn, a, b, d))
        elif k < 0.65:
            self.e(r(g.choice([0, 2, 3]), 0, b, d, g.randrange(32)))
        else:
            self.e(i(g.choice([8, 9, 10, 11, 12, 13, 14, 15]), a, d, g.choice([g.getrandbits(16), 0, 1, 0xFFFF, 0x7FFF, 0x8000])))
            if self.w[-1] >> 26 == 15:
                self.w[-1] &= ~(31 << 21)

    def offset(self, size):
        g = self.g
        o = g.choice([0, 0, 0x7F00, -0x8000]) + g.randrange(0, 64)
        return o if size == 1 or g.random() < 0.03 else o & ~(size - 1)

    def mem(self, slot=False):
        """A load or store; in a delay slot loads go to 24 or 25."""
        g = self.g
        op, size = g.choice([(0x20, 1), (0x21, 2), (0x22, 1), (0x23, 4), (0x24, 1), (0x25, 2), (0x26, 1),
                             (0x28, 1), (0x29, 2), (0x2A, 1), (0x2B, 4), (0x2B, 4), (0x2E, 1), (0x31, 4), (0x39, 4)])
        base = g.choice([RAM0, RAM0, RAM1])
        if not slot and self.pages and g.random() < 0.25:
            va = g.choice(self.pages) << 12 | g.randrange(64)
            self.li(1, va if size == 1 else va & ~(size - 1))
            base, o = 1, 0
        else:
            o = self.offset(size)
        if op >= 0x30:
            self.e(i(op, base, g.randrange(32), o))
            if op == 0x31:
                self.e(NOP)
        elif op >= 0x28:
            self.e(i(op, base, self.src(), o))
        else:
            d = g.choice([24, 25]) if slot else g.choice(GP)
            while op in (0x22, 0x26) and d in self.bad:         # they merge with their register
                if slot:
                    op = 0x24
                    break
                d = g.choice(GP)
            self.e(i(op, base, d, o))
            self.bad = {d}
            if op in (0x22, 0x26) and not slot and g.random() < 0.7:     # the other half, back to back
                self.e(i(op ^ 4, base, d, o + 3 if op == 0x22 else o - 3))
                self.bad = {d}

    def slot(self):
        g = self.g
        if g.random() < 0.3:
            self.mem(True)
        elif g.random() < 0.1:
            self.e(g.choice([NOP, r(12), r(13)]))               # SYSCALL, BREAK
        else:
            self.alu()

    # ---- groups
    def muldiv(self):
        g = self.g
        a, b = g.choice(GP), g.choice(GP)
        fn = g.choice([0x18, 0x19, 0x1A, 0x1B])
        self.e(ORI(b, 0 if b in self.bad else b, 1))
        self.e(NOP, r(fn, a, b))
        for _ in range(g.randrange(4)):
            self.alu()
        self.e(r(0x10, rd=g.choice(GP)), r(0x12, rd=g.choice(GP)), NOP, NOP)
        if g.random() < 0.3:
            self.e(r(g.choice([0x11, 0x13]), g.choice(GP)), r(0x10, rd=g.choice(GP)), r(0x12, rd=g.choice(GP)), NOP, NOP)

    def hop(self):
        """A branch or jump forward over a few instructions."""
        g = self.g
        n = 'L%d' % len(self.w)
        k = g.randrange(10)
        if k < 6:
            a, b = self.src(), self.src()
            if g.random() < 0.3:
                b = a
            link = a if a != 31 else 3 if 2 in self.bad else 2  # a linking branch may not read $31
            self.branch(g.choice([i(4, a, b, 0), i(5, a, b, 0), i(6, a, 0, 0), i(7, a, 0, 0),
                                  i(1, a, 0, 0), i(1, a, 1, 0), i(1, link, 16, 0),
                                  i(1, link, 17, 0)]), n)
        elif k < 8:
            self.branch(g.choice([2, 3]) << 26, n, 'j')
        else:
            self.branch(LUI(1, 0), n, 'hi')
            self.branch(ORI(1, 1, 0), n, 'lo')
            self.w.append(r(8, 1) if k == 8 else r(9, 1, rd=31))
        self.bad = set() if k >= 6 else self.bad
        self.slot()
        for _ in range(g.randrange(5)):
            self.bad |= {24, 25}
            self.alu() if g.random() < 0.6 else self.mem()
        keep = set(self.bad)
        self.label(n)
        self.bad |= keep

    def fault(self):
        g = self.g
        self.e(g.choice([r(12) | g.getrandbits(20) << 6, r(13) | g.getrandbits(20) << 6,
                         r(g.choice([1, 5, 0x0A, 0x0B, 0x0E, 0x14, 0x28, 0x3F])),
                         g.choice([0x14, 0x15, 0x1C, 0x1F, 0x27, 0x2C]) << 26 | g.getrandbits(26),
                         0x48000000 | g.getrandbits(16), 0x4C000000 | g.getrandbits(16),    # COP2, COP3 unusable
                         i(g.choice([0x32, 0x3A]), RAM1, 2, 0)]))                           # LWC2, SWC2

    def fpu(self):
        g = self.g
        k = g.random()
        fr = lambda: g.randrange(16) * 2
        if k < 0.4:
            f = g.randrange(32)
            d = g.choice(GP)
            self.e(NOP, 0x44800000 | g.choice(GP) << 16 | f << 11, NOP, 0x44000000 | d << 16 | f << 11)
            self.bad = {d}
            return
        if k < 0.55:                                            # zeros, infinities, denormals, NaNs
            fmt = g.choice([16, 17])
            a, b, d = (2 * v for v in g.sample(range(16), 3))
            for f in (a, b):
                hi = g.choice([0, 0x7F800000, 0x7FC00000, 0x3FC00000, 1] if fmt == 16 else
                              [0, 0x7FF00000, 0x7FF80000, 0x3FF80000, 1]) | g.randrange(2) << 31
                lo = g.choice([0, 0, 1])
                self.e(LUI(1, hi >> 16), ORI(1, 1, hi & 0xFFFF if fmt == 17 else hi & 0xFFFF | lo),
                       0x44800000 | 1 << 16 | (f + (fmt == 17)) << 11, ORI(1, 0, lo),
                       0x44800000 | 1 << 16 | (f + (fmt == 16)) << 11, NOP)
            self.e(ORI(1, 0, g.choice([0, 0x800, 0xF80]) | g.randrange(4)), 0x44C00000 | 1 << 16 | 31 << 11, NOP)
            op = 0x44000000 | fmt << 21
            two = op | b << 16 | a << 11
            one = op | a << 11 | d << 6
            x = g.choice(GP[:-2])
            for ins in g.sample([two | d << 6 | g.randrange(4), two | 0x30 | g.randrange(16), one | 6,
                                 one | g.choice([5, 7]), one | 0x24, one | (0x21 if fmt == 16 else 0x20)], 3):
                self.e(ins, NOP, NOP, 0x44400000 | x << 16 | 31 << 11, NOP, NOP)          # CFC1 FCSR
            self.e(i(0x39, RAM1, d, g.randrange(16) * 4), i(0x39, RAM1, d + 1, g.randrange(16) * 4),
                   0x44C00000 | 31 << 11, NOP)                                            # FCSR = 0
            self.bad = {x}
            return
        # Two small integers, not 0, converted, then an operation, its FCSR and a compare
        a, b, d = g.sample(range(16), 3)
        a, b, d = 2 * a, 2 * b, 2 * d
        fmt = g.choice([16, 17])
        for f in (a, b):
            self.e(ADDIU(1, 0, g.choice([-1, 1]) * g.randrange(1, 0x7FFF)), 0x44800000 | 1 << 16 | f << 11, NOP,
                   0x46800000 | f << 11 | f << 6 | (0x20 if fmt == 16 else 0x21))
        op = 0x44000000 | (fmt | 16) << 21
        self.e(op | b << 16 | a << 11 | d << 6 | g.choice([0, 1, 2, 3]))
        self.e(op | b << 16 | a << 11 | g.choice([0x32, 0x3C, 0x3E]), NOP)                # C.EQ, C.LT, C.LE
        n = 'L%d' % len(self.w)
        self.branch(0x45000000 | g.randrange(2) << 16, n)
        self.slot()
        self.bad |= {24, 25}
        self.alu()
        self.label(n)
        x = g.choice(GP[:-2])
        self.e(0x44400000 | x << 16 | 31 << 11, NOP, NOP)                                 # CFC1 FCSR
        self.e(i(0x39, RAM1, d, g.randrange(16) * 4), i(0x39, RAM1, d + 1, g.randrange(16) * 4))

    def tlb(self):
        g = self.g
        k = g.random() if not self.loop else 1 - g.random() / 2  # a loop would write the page twice
        if k < 0.5:                                             # TLBWR of a page never used before
            self.fresh += 1
            vpn = self.fresh
            self.tlb_regs(vpn, 0, self.ppn(), g.choice([0x700, 0xF00, 0x300, 0xB00, 0x500]))
            self.e(TLBWR, NOP, NOP)
            self.pages = self.pages[-12:] + [vpn]
        elif k < 0.8:
            self.li(1, (g.choice(self.pages) << 12))
            self.e(MTC0(1, 10), NOP, NOP, TLBP, NOP, NOP, MFC0(2, 0), NOP)
        else:
            self.e(ADDIU(1, 0, g.randrange(8) << 8), MTC0(1, 0), NOP, NOP, TLBR, NOP, NOP, MFC0(2, 10), NOP, MFC0(3, 2), NOP)
            self.li(1, 0)
            self.e(MTC0(1, 10), NOP, NOP)

    def ppn(self):
        return 0x100 + self.g.choice([0, 8, 16])                # pages that share cache lines

    def tlb_regs(self, vpn, pid, ppn, bits):
        self.li(1, vpn << 12 | pid << 6)
        self.e(MTC0(1, 10))
        self.li(1, ppn << 12 | bits)
        self.e(MTC0(1, 2), NOP, NOP)

    def cp0(self):
        g = self.g
        k = g.random()
        d = g.choice(GP)
        if k < 0.7:
            self.e(MFC0(d, g.choice([0, 1, 2, 4, 8, 10, 12, 13, 14, 15])))
            self.bad = {d}
        elif k < 0.85:                                          # a software interrupt
            self.e(ADDIU(1, 0, g.choice([0x100, 0x200, 0x300])), MTC0(1, 13))
        else:                                                   # Context's base
            self.li(1, g.getrandbits(11) << 21)
            self.e(MTC0(1, 4), NOP, MFC0(d, 4), NOP)

    def isolate(self):
        """The data cache alone, with interrupts off; only from uncached code."""
        g = self.g
        self.li(1, (SR_RUN & ~1) | 0x10000)
        self.e(ADDIU(2, 0, 0), MTC0(0, 13), NOP, NOP)
        self.li(2, SR_RUN & ~1)
        self.e(MTC0(2, 12), NOP, NOP, NOP, MTC0(1, 12), NOP, NOP, NOP)
        for _ in range(g.randrange(2, 12)):
            o, d = g.choice([0, 0x7F00, -0x8000]) + 4 * g.randrange(16), g.choice(GP)
            self.e(g.choice([i(0x2B, RAM0, d, o), i(0x28, RAM0, d, o + g.randrange(4)), i(0x23, RAM0, d, o)]), NOP, MFC0(d, 12), NOP)
        self.li(1, (SR_RUN & ~1) | 0x100000)                    # a 1 written to PE clears it, and reads 0
        self.li(2, SR_RUN)
        self.e(MTC0(1, 12), NOP, NOP, NOP, MFC0(g.choice(GP[1:]), 12), NOP, MTC0(2, 12), NOP, NOP)

    def body(self, n):
        g = self.g
        for _ in range(n):
            k = g.random()
            if k < 0.35: self.alu()
            elif k < 0.62: self.mem()
            elif k < 0.76: self.hop()
            elif k < 0.82: self.muldiv()
            elif k < 0.87: self.fpu()
            elif k < 0.91: self.fault()
            elif k < 0.95: self.tlb()
            else: self.cp0()

    def build(self, blocks):
        g = self.g
        self.branch(2 << 26, 'main', 'j')
        self.e(NOP)
        while len(self.w) < 0x100 // 4:
            self.w.append(NOP)
        self.e(MFC0(K0, 4), NOP, ADDIU(K0, 0, 1))               # TLB refill: Context, then as the rest
        while len(self.w) < 0x180 // 4:
            self.w.append(NOP)
        self.e(MFC0(K0, 13), NOP, i(12, K0, K1, 0x7C))
        self.branch(i(5, K1, 0, 0), 'exc')
        self.e(MFC0(K1, 8))
        self.e(LUI(K1, 0xBFA0), i(0x23, K1, K0, 0), NOP, LUI(K1, 0xBFA2), i(0x23, K1, K0, 0), MTC0(0, 13), NOP,
               MFC0(K0, 14), NOP, r(8, K0), RFE)
        self.label('exc')
        self.e(MFC0(K1, 10), NOP, MFC0(K1, 12), NOP, MFC0(K0, 14), NOP, ADDIU(K0, K0, 4), r(8, K0), RFE)
        self.label('main')
        self.li(1, 0x20400000)
        self.e(MTC0(1, 12), NOP, NOP, 0x44C0F800, NOP, NOP)     # CU1, BEV; FCSR = 0
        self.li(RAM0, 0x80108000)
        self.li(RAM1, 0xA0108000)
        for n in range(64):                                     # an entry of its own for each, never matched
            self.li(1, 0x80000000 | n << 12)
            self.e(MTC0(1, 10), ADDIU(1, 0, n << 8), MTC0(1, 0), MTC0(0, 2), NOP, NOP, TLBWI, NOP)
        # Entries 0-7: kuseg and kseg2 pages, cached or not, some read only, invalid or of another PID
        for n, bits in enumerate([0x700, 0xF00, 0x600, 0xE00, 0x300, 0xB00, 0x500, 0x600]):
            vpn = (0x00010 if n & 1 else 0xC0010) + n
            self.tlb_regs(vpn, 5 if n == 7 else 0, self.ppn(), bits)
            self.e(ADDIU(1, 0, n << 8), MTC0(1, 0), NOP, NOP, TLBWI, NOP)
            self.pages.append(vpn)
        self.li(1, 0)
        self.e(MTC0(1, 10))
        for x in GP + [31]:
            self.li(x, g.choice([g.getrandbits(32), g.getrandbits(8), 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF]))
        # The timers: counter 2 divides by 4, counters 0 and 1 interrupt
        self.li(1, 0xBFB40000)
        n0, n1 = g.randrange(60, 400), g.randrange(60, 400)
        for reg, v in ((3, 0xB4), (2, 4), (2, 0), (3, 0x34), (0, n0 & 255), (0, n0 >> 8),
                       (3, 0x74), (1, n1 & 255), (1, n1 >> 8)):
            self.e(ADDIU(K0, 0, v), i(0x28, 1, K0, reg * 4))
        self.li(1, SR_RUN)
        self.e(MTC0(1, 12), NOP, NOP)
        for b in range(blocks):
            seg = g.choice([0xBFC00000, 0x9FC00000, 0x9FC00000])
            n = 'B%d' % b
            self.seg = seg
            self.branch(LUI(1, 0), n, 'hi')
            self.branch(ORI(1, 1, 0), n, 'lo')
            self.e(r(8, 1), NOP)
            self.label(n)
            if seg == 0xBFC00000 and g.random() < 0.3:
                self.isolate()
            if g.random() < 0.4:                                # a loop
                self.e(ADDIU(LOOP, 0, g.randrange(2, 5)))
                self.label(n + 'l')
                self.loop = True
                self.body(g.randrange(5, 20))
                self.loop = False
                self.e(NOP, ADDIU(LOOP, LOOP, -1))
                self.branch(i(7, LOOP, 0, 0), n + 'l')
                self.slot()
                self.e(NOP)
            else:
                self.body(g.randrange(10, 40))
        self.li(1, 0x20400000)
        self.e(MTC0(1, 12), NOP, NOP)
        for x in GP:                                            # everything out to memory
            self.e(i(0x2B, RAM1, x, 4 * x))
        self.label('end')
        self.branch(i(4, 0, 0, 0), 'end')
        self.e(NOP)
        for at, n, kind, seg in self.fix:
            to = self.labels[n]
            va = seg + 4 * to
            if kind == 'b':
                d = to - at - 1
                assert -0x8000 <= d < 0x8000
                self.w[at] |= d & 0xFFFF
            elif kind == 'j':
                self.w[at] |= (va >> 2) & 0x3FFFFFF
            else:
                self.w[at] |= va >> 16 if kind == 'hi' else va & 0xFFFF


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--blocks', type=int, default=300)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    w = Gen(a.seed, a.blocks).w
    assert len(w) <= 0x10000, 'the program does not fit the PROM'
    with open(a.out, 'wb') as f:
        f.write(b''.join(x.to_bytes(4, 'big') for x in w).ljust(0x40000, b'\0'))


if __name__ == '__main__':
    main()
