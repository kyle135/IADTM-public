#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Constrained-random SH-2 programs for the Saturn Gate 1 trace suite.

Writes machine code directly (no assembler), so it runs without the sh-elf toolchain.
A program is a raw big-endian image from address 0:

    0x00000  vector table: PC = 0x400, SP = 0x000F0000, every other vector -> 0x200
    0x00200  SLEEP (a program that takes an exception stops there; the traces still
             have to match)
    0x00400  init: GBR = DATA, MACH, MACL, SR (random M, Q, S, T; I = 15) and R0-R14
             from a literal pool; R14 = DATA, which no generated instruction writes
    ...      body: blocks of one to four instructions, then SLEEP
    0x10000  DATA: 4 KB of random bytes

Blocks: one ALU, shift, compare, multiply, divide-step or system instruction; a memory
access with its own setup (the base register is R14 plus an aligned offset, R0 a small
index), so every access lands in DATA; or a forward branch to a later block's start
(BT, BF, BT/S, BF/S, BRA, BSR) with an ALU instruction in the delay slot. Destination
registers are R0-R13: R14 and R15 (the stack) are never written. With sh1=True the
SH-2-only instructions are not generated. With cache=True (Saturn Gate 2) init first
purges the cache and enables it (CCR = H'10, then H'01), so the body's fetches and its
DATA accesses run through it: hits, fills and replacement, with every access coherent
(the body writes only through the cache area).
"""

import random

DATA = 0x10000
DATA_SIZE = 0x1000
CODE = 0x400
SP = 0x000F0000
HANDLER = 0x200
CCR = 0xFFFFFE92

OP_SLEEP = 0x001B
OP_NOP = 0x0009


def _nm(base, n, m):
    return base | (n << 8) | (m << 4)


def _n(base, n):
    return base | (n << 8)


class Program:
    def __init__(self, seed, length, sh1=False, cache=False, dshift=False):
        self.dshift = dshift
        self.rng = random.Random(seed)
        self.sh1 = sh1
        self.cache = cache
        self.length = length

    # -- values -----------------------------------------------------------------------
    def value(self):
        r = self.rng.random()
        if r < 0.25:
            return self.rng.choice([0, 1, 2, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, 0x8000,
                                    0x7FFF, 0xFFFF, 0xFF, 0x80, 0x00010000, 0xFFFF8000])
        if r < 0.4:
            return (self.rng.randrange(0, 0x100) - (0x100 if self.rng.random() < 0.5 else 0)) & 0xFFFFFFFF
        return self.rng.getrandbits(32)

    def dst(self):
        return self.rng.randrange(14)

    def src(self):
        return self.rng.randrange(16)

    # -- one instruction with no memory access and no branch --------------------------
    def alu(self):
        g = self.rng
        n, m = self.dst(), self.src()
        imm = g.getrandbits(8)
        choices = [
            lambda: _nm(0x6003, n, m),                        # MOV Rm,Rn
            lambda: _n(0xE000, n) | imm,                      # MOV #imm,Rn
            lambda: _n(0x0029, n),                            # MOVT
            lambda: _nm(0x6008, n, m), lambda: _nm(0x6009, n, m),   # SWAP.B/W
            lambda: _nm(0x200D, n, m),                        # XTRCT
            lambda: _nm(0x300C, n, m), lambda: _n(0x7000, n) | imm,  # ADD
            lambda: _nm(0x300E, n, m), lambda: _nm(0x300F, n, m),   # ADDC ADDV
            lambda: _nm(0x3008, n, m), lambda: _nm(0x300A, n, m),   # SUB SUBC
            lambda: _nm(0x300B, n, m),                        # SUBV
            lambda: _nm(0x600B, n, m), lambda: _nm(0x600A, n, m),   # NEG NEGC
            lambda: _nm(0x3000 | g.choice([0, 2, 3, 6, 7]), self.src(), m),  # CMP/xx
            lambda: _n(0x4015, self.src()), lambda: _n(0x4011, self.src()),  # CMP/PL PZ
            lambda: 0x8800 | imm,                             # CMP/EQ #imm,R0
            lambda: _nm(0x200C, self.src(), m),               # CMP/STR
            lambda: _nm(0x2007, self.src(), m), lambda: 0x0019,      # DIV0S DIV0U
            lambda: _nm(0x3004, n, m), lambda: _nm(0x3004, n, m),   # DIV1 (twice as often)
            lambda: _nm(0x600E, n, m), lambda: _nm(0x600F, n, m),   # EXTS.B/W
            lambda: _nm(0x600C, n, m), lambda: _nm(0x600D, n, m),   # EXTU.B/W
            lambda: _nm(0x200F, self.src(), m), lambda: _nm(0x200E, self.src(), m),  # MULS/MULU.W
            lambda: _nm(0x2009, n, m), lambda: _nm(0x200B, n, m),   # AND OR
            lambda: _nm(0x200A, n, m), lambda: _nm(0x6007, n, m),   # XOR NOT
            lambda: _nm(0x2008, self.src(), m),               # TST
            lambda: 0xC800 | (g.randrange(4) << 8) | imm,     # TST/AND/XOR/OR #imm,R0
            lambda: _n(g.choice([0x4000, 0x4001, 0x4004, 0x4005, 0x4020, 0x4021, 0x4024,
                                 0x4025, 0x4008, 0x4009, 0x4018, 0x4019, 0x4028, 0x4029]), n),
            lambda: g.choice([0x0008, 0x0018, 0x0028, OP_NOP]),      # CLRT SETT CLRMAC NOP
            lambda: _n(g.choice([0x400A, 0x401A, 0x402A]), self.src()),  # LDS MACH MACL PR
            lambda: _n(g.choice([0x000A, 0x001A, 0x002A]), n),       # STS
            lambda: _n(g.choice([0x0002, 0x0012, 0x0022]), n),       # STC SR GBR VBR
            lambda: _n(0x400E, self.src()),                   # LDC Rm,SR
            lambda: 0xC700 | imm,                             # MOVA
            lambda: _n(0x9000, n) | imm, lambda: _n(0xD000, n) | imm,  # MOV.W/L @(d,PC)
        ]
        if not self.sh1:
            choices += [
                lambda: _nm(0x300D, self.src(), m), lambda: _nm(0x3005, self.src(), m),  # DMULS DMULU
                lambda: _nm(0x0007, self.src(), m),           # MUL.L
                lambda: _n(0x4010, n), lambda: _n(0x4010, n),  # DT
            ]
        if self.dshift:                                       # SHAD SHLD (the SH-3's)
            choices += [lambda: _nm(0x400C, n, m), lambda: _nm(0x400D, n, m)] * 2
        return [g.choice(choices)()]

    # -- a memory access with its setup -------------------------------------------------
    def base(self, reg, size, extra=0):
        """MOV R14,reg; ADD #off,reg: reg = DATA + an aligned offset in 0-127."""
        off = self.rng.randrange(0, 128 - extra) & ~(size - 1)
        return [_nm(0x6003, reg, 14), _n(0x7000, reg) | off]

    def memory(self):
        g = self.rng
        size_code = g.randrange(3)
        size = 1 << size_code
        n, m = self.dst(), self.dst()
        kind = g.randrange(14)
        if kind == 0:                                         # MOV.x @Rm,Rn
            return self.base(m, size) + [_nm(0x6000 | size_code, n, m)]
        if kind == 1:                                         # MOV.x Rm,@Rn
            return self.base(n, size) + [_nm(0x2000 | size_code, n, self.src())]
        if kind == 2:                                         # MOV.x Rm,@-Rn
            return self.base(n, size, 4) + [_n(0x7000, n) | size,
                                            _nm(0x2004 | size_code, n, self.src())]
        if kind == 3:                                         # MOV.x @Rm+,Rn
            return self.base(m, size, 4) + [_nm(0x6004 | size_code, n, m)]
        if kind == 4:                                         # MOV.x @(R0,Rm),Rn / Rm,@(R0,Rn)
            b = g.randrange(1, 14)
            seq = self.base(b, size) + [0xE000 | (g.randrange(0, 64) & ~(size - 1))]
            if g.random() < 0.5:
                return seq + [_nm(0x000C | size_code, n, b)]
            return seq + [_nm(0x0004 | size_code, b, self.src())]
        if kind == 5:                                         # @(disp,Rn) forms
            d = g.randrange(16)
            if size == 4:
                if g.random() < 0.5:
                    return self.base(m, 4) + [_nm(0x5000, n, m) | d]
                return self.base(n, 4) + [_nm(0x1000, n, self.src()) | d]
            op = (0x8400 if g.random() < 0.5 else 0x8000) | (size_code << 8)
            return self.base(m, size) + [op | (m << 4) | d]
        if kind == 6:                                         # @(disp,GBR) forms
            d = g.getrandbits(8)
            return [0xC000 | ((4 if g.random() < 0.5 else 0) + size_code) << 8 | d]
        if kind == 7:                                         # x.B #imm,@(R0,GBR)
            return [0xE000 | g.randrange(0, 128), 0xCC00 | (g.randrange(4) << 8) | g.getrandbits(8)]
        if kind == 8:                                         # TAS.B
            return self.base(n, 1) + [_n(0x401B, n)]
        if kind in (9, 10):                                   # MAC.W / MAC.L
            long = kind == 10 and not self.sh1
            sz = 4 if long else 2
            seq = self.base(n, sz, 8) + self.base(m, sz, 8)
            return seq + [_nm(0x000F if long else 0x400F, n, m)]
        if kind == 11:                                        # LDS.L / LDC.L SR @Rm+
            op = g.choice([0x4006, 0x4016, 0x4026, 0x4007])
            return self.base(m, 4, 4) + [_n(op, m)]
        if kind == 12:                                        # STS.L / STC.L @-Rn
            op = g.choice([0x4002, 0x4012, 0x4022, 0x4003, 0x4013, 0x4023])
            return self.base(n, 4, 8) + [_n(0x7000, n) | 4, _n(op, n)]
        return self.alu()

    # -- program -----------------------------------------------------------------------
    def blocks(self):
        """A list of blocks: ("code", [ops]) or ("branch", op_base, target_block, slot)."""
        out = []
        count = 0
        while count < self.length:
            r = self.rng.random()
            if r < 0.15:
                kinds = [0x8900, 0x8B00, 0xA000, 0xB000]          # BT BF BRA BSR
                if not self.sh1:
                    kinds += [0x8D00, 0x8F00]                     # BT/S BF/S
                out.append(("branch", self.rng.choice(kinds),
                            len(out) + self.rng.randrange(1, 5), self.alu()[0]))
                count += 2
            elif r < 0.45:
                ops = self.memory()
                out.append(("code", ops))
                count += len(ops)
            else:
                ops = self.alu()
                out.append(("code", ops))
                count += 1
        out.append(("code", [OP_SLEEP, OP_NOP]))
        return out

    def build(self):
        g = self.rng
        image = bytearray(DATA + DATA_SIZE)

        def put32(addr, v):
            image[addr:addr + 4] = (v & 0xFFFFFFFF).to_bytes(4, "big")

        def put16(addr, v):
            image[addr:addr + 2] = (v & 0xFFFF).to_bytes(2, "big")

        put32(0, CODE)
        put32(4, SP)
        for v in range(2, 256):
            put32(4 * v, HANDLER)
        put16(HANDLER, OP_SLEEP)
        put16(HANDLER + 2, OP_NOP)
        image[DATA:DATA + DATA_SIZE] = bytes(g.getrandbits(8) for _ in range(DATA_SIZE))

        # init: (register, value) loads through R1 for the control registers
        sr = 0xF0 | g.choice([0, 1]) | (g.choice([0, 2])) | (g.choice([0, 0x100])) | \
            (g.choice([0, 0x200]))
        loads = [(1, DATA, [0x411E]),               # LDC R1,GBR
                 (1, self.value(), [0x410A]),       # LDS R1,MACH
                 (1, self.value(), [0x411A]),       # LDS R1,MACL
                 (1, sr, [0x410E])]                 # LDC R1,SR
        if self.cache:                              # MOV #H'10,R0; MOV.B R0,@R1 (CP);
            loads.insert(0, (1, CCR, [0xE010, 0x2100, 0xE001, 0x2100]))   # #1: CE
        loads += [(r, self.value(), []) for r in range(14)] + [(14, DATA, [])]
        n_ops = sum(1 + len(extra) for _, _, extra in loads) + 2   # + BRA, NOP
        pool = (CODE + 2 * n_ops + 3) & ~3
        pc = CODE
        for i, (reg, value, extra) in enumerate(loads):
            lit = pool + 4 * i
            disp = (lit - ((pc + 4) & ~3)) // 4
            assert 0 <= disp < 256
            put16(pc, 0xD000 | (reg << 8) | disp)
            put32(lit, value)
            pc += 2
            for op in extra:
                put16(pc, op)
                pc += 2
        body = pool + 4 * len(loads)
        disp = (body - (pc + 4)) // 2
        put16(pc, 0xA000 | (disp & 0xFFF))          # BRA body
        put16(pc + 2, OP_NOP)

        # body: lay out blocks, then resolve branches
        blocks = self.blocks()
        addrs, a = [], body
        for b in blocks:
            addrs.append(a)
            a += 2 * (len(b[1]) if b[0] == "code" else 2)
        assert a <= DATA, "program too long for the code area"
        for b, addr in zip(blocks, addrs):
            if b[0] == "code":
                for k, op in enumerate(b[1]):
                    put16(addr + 2 * k, op)
            else:
                _, op, target, slot = b
                tgt = addrs[min(target, len(blocks) - 1)]
                disp = (tgt - (addr + 4)) // 2
                if op in (0xA000, 0xB000):
                    put16(addr, op | (disp & 0xFFF))
                else:
                    assert -128 <= disp < 128
                    put16(addr, op | (disp & 0xFF))
                put16(addr + 2, slot)
        return bytes(image)


def generate(seed, length, sh1=False, cache=False, dshift=False):
    return Program(seed, length, sh1, cache, dshift).build()
