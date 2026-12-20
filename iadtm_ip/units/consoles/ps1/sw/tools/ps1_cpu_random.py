#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Constrained-random MIPS I program generator for the PS1 Gate 1 trace comparison.

The generator encodes instructions itself and runs ps1_mips_ref's interpreter in lockstep
while it writes them, so every choice is made against the exact architectural state the
instruction will see:

  * ADD, ADDI and SUB are emitted only when they do not overflow (no traps).
  * No branch or jump sits in a delay slot; only canonical encodings are used.
  * Load delay slots are exercised on purpose: the next instruction reads the load's
    target about a quarter of the time, and often writes it or loads it again. With
    --no-hazards it never reads it (for a core that interlocks loads).
  * HI/LO writes may land while a MULT or DIV is still running (DuckStation's
    later-write-wins order). With --no-hazards, HI/LO is read after each MULT/DIV before
    anything writes it again, and two instructions follow each MFHI/MFLO first.

Interrupts: each program enables Cause.IP2 and I_MASK bits 0, 2, 4, 5 and 6, and raises
interrupt-controller sources 0, 2 and 8 through the bench's port (a store to 0x1F802104)
at random points; a handler at 0xBFC00180 that uses only $k1 lowers them, acknowledges
I_STAT and returns to EPC. Where the RTL takes each interrupt is replayed into the reference
model, so interrupts land in delay slots, between loads and their users, inside
multi-instruction sequences, and during multiplies and divides.

COP2: SR.CU2 is set, and MTC2/CTC2/LWC2 write and MFC2/CFC2/SWC2 read random GTE
registers, so every register's transfer rules are checked by reading values back.

An interrupt between a load and its delay-slot instruction lets the load land first, so
that instruction reads the new value instead of the old: what it computes depends on
timing. The generator taints such values (registers, HI/LO and memory bytes, propagated
through every instruction the lockstep model executes) and never lets a tainted value or
a pending load decide a branch or a possible overflow trap, so every program follows
the path it was generated for wherever the interrupts land. GTE registers are written
only from clean values, so they never carry taint.

Branches are forward (their outcome is known when they are emitted; the skipped words
hold poison that would show up in the trace if executed), except the back edge of short
counted loops. Code alternates between the BIOS (kseg1, uncached fetch) and main RAM
(kseg0, which ps1_cpu fetches through its instruction cache) through JR/JALR. Data goes
to a kseg0 window, a kseg1 window, a kuseg or kseg1 alias of the kseg0 window, and the
scratchpad, with a hot spot (store-to-load traffic) and a wide spread; a few accesses
write and read the cache-control register.

GTE mode (--gte): each block loads random values into the registers the
GTE commands use (plausible ranges half the time, full random words otherwise), issues
one to four of the 22 commands with random fields (the ignored command bits random too),
and reads every result register, the colour FIFO and FLAG back. Before half the blocks'
commands it raises a software interrupt, which lands on or near them; the handler then
returns past a command it finds at EPC, as the PS1's BIOS does (on the R3000A the command
has run by then), so a command the CPU killed for an interrupt would be lost.

Memory mode (--mem): the cache-control register turns the instruction cache on and the
program stays in main RAM, so fetches do not slow the data side down. Over half the
instructions are loads and stores, in short loops that run from the cache and raise
interrupts between stores.

Output: <out>.bios.hex and <out>.ram.hex ($readmemh word images).
"""

import argparse
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ps1_mips_ref import BIOS_SIZE, M32, RESET_PC, Cpu, CpuError, Memory, s16, s32  # noqa: E402

CODE_A = RESET_PC + 0x200         # BIOS, kseg1, after the reset jump and the handler
HANDLER = RESET_PC + 0x180
CODE_A_END = 0xBFC00000 + BIOS_SIZE - 0x100
CODE_B = 0x80001000               # main RAM, kseg0
CODE_B_END = 0x80010000
DATA0 = 0x80018000                # cached data window (physical 0x18000 +/- 4 KB)
DATA1 = 0xA0028000                # uncached data window (physical 0x28000 +/- 4 KB)
DATA_SPAN = 0x1000
SPAD_KUSEG = 0x1F800000           # scratchpad, through kuseg or kseg0
SPAD_KSEG0 = 0x9F800000
SPAD_HOT = (0x000, 0x040)         # scratchpad words the prologue initializes
SPAD_TOP = (0x3C0, 0x400)
CACHE_CONTROL = 0xFFFE0130

ALIAS, LOOP, FP, K0, K1, GP, SP, RA = 23, 24, 30, 26, 27, 28, 29, 31
BASES = (GP, SP, ALIAS, FP)
GENERAL = [r for r in range(1, 32) if r not in (ALIAS, LOOP, FP, K0, K1, GP, SP)]
POISON = 0x3C01DEAD               # lui $at,0xDEAD: never on the executed path

INTERESTING = [0, 1, 2, 0xFFFFFFFF, 0xFFFFFFFE, 0x80000000, 0x7FFFFFFF, 0x80000001,
               0x7FFFFFFE, 0x0000FFFF, 0xFFFF0000, 0x00008000, 0xFFFF8000, 0x00007FFF,
               0x55555555, 0xAAAAAAAA, 31, 32, 33]
INTERESTING_IMM = [0, 1, 0xFFFF, 0x7FFF, 0x8000, 0x8001, 0x00FF, 0xFF00, 31, 32]

R_ALU = {"addu": 0x21, "subu": 0x23, "and": 0x24, "or": 0x25, "xor": 0x26, "nor": 0x27,
         "slt": 0x2A, "sltu": 0x2B, "add": 0x20, "sub": 0x22}
I_ALU = {"addi": 8, "addiu": 9, "slti": 10, "sltiu": 11, "andi": 12, "ori": 13, "xori": 14}
SHIFT_FIXED = {"sll": 0x00, "srl": 0x02, "sra": 0x03}
SHIFT_VAR = {"sllv": 0x04, "srlv": 0x06, "srav": 0x07}
LOADS = {"lb": (32, 1), "lh": (33, 2), "lwl": (34, 1), "lw": (35, 4), "lbu": (36, 1),
         "lhu": (37, 2), "lwr": (38, 1)}
STORES = {"sb": (40, 1), "sh": (41, 2), "swl": (42, 1), "sw": (43, 4), "swr": (46, 1)}


def r_type(fn, rs=0, rt=0, rd=0, sa=0):
    return (rs << 21) | (rt << 16) | (rd << 11) | (sa << 6) | fn


def i_type(op, rs, rt, imm):
    return (op << 26) | (rs << 21) | (rt << 16) | (imm & 0xFFFF)


def j_type(op, target):
    return (op << 26) | ((target >> 2) & 0x03FFFFFF)


def branch_offset(branch_pc, target):
    return ((target - branch_pc - 4) >> 2) & 0xFFFF


class Generator:
    def __init__(self, seed, length, hazards=True, gte=False, mem=False):
        self.rng = random.Random(seed)
        self.length = length
        self.hazards = hazards
        self.gte = gte
        self.mem = mem
        self.image = Memory()          # initial image, written out at the end
        self.cpu = Cpu(Memory())       # lockstep model; its memory changes as it runs
        # Interrupts depend on the RTL's timing: the lockstep model never takes them
        # (replay mode with no points), and nothing a program computes depends on them.
        self.cpu.replay_interrupts = True
        self.ep = {"A": CODE_A, "B": CODE_B}
        self.region = "A"
        self.emitted = 0
        self.hilo_busy = False         # MULT/DIV result not yet read
        self.since_mf = 99             # instructions since the last MFHI/MFLO
        # Values that depend on where interrupts land (see the module docstring)
        self.tainted = set()           # registers
        self.tainted_hilo = False
        self.tainted_bytes = set()     # physical byte addresses

    # Image and lockstep execution ------------------------------------------------
    def poke(self, vaddr, word):
        phys = Memory.translate(vaddr)
        for memory in (self.image, self.cpu.mem):
            array, offset = memory._region(phys)
            array[offset:offset + 4] = word.to_bytes(4, "little")

    @property
    def pc(self):
        return self.ep[self.region]

    def emit(self, word):
        self.poke(self.pc, word)
        self.ep[self.region] += 4

    def access_bytes(self, ins):
        """Physical bytes a load or store touches, from the registers before it runs."""
        op = ins >> 26
        addr = (self.cpu.r[(ins >> 21) & 31] + s16(ins)) & M32
        size = {32: 1, 36: 1, 40: 1, 33: 2, 37: 2, 41: 2}.get(op, 4)
        if op in (34, 42):                                  # LWL/SWL: bytes 0..k
            first, size = addr & ~3, (addr & 3) + 1
        elif op in (38, 46):                                # LWR/SWR: bytes k..3
            first, size = addr, 4 - (addr & 3)
        else:
            first = addr
        phys = Memory.translate(first)
        return {phys + k for k in range(size)}

    def update_taint(self, ins, read_pending, touched):
        op, rs, rt, rd, fn = ins >> 26, (ins >> 21) & 31, (ins >> 16) & 31, (ins >> 11) & 31, ins & 63
        t = self.tainted
        def dirty(*regs):
            return read_pending or any(r in t for r in regs if r)
        def set_reg(reg, value):
            if reg:
                (t.add if value else t.discard)(reg)
        if op == 0:
            if fn in (0x00, 0x02, 0x03):
                set_reg(rd, dirty(rt))
            elif fn in (0x18, 0x19, 0x1A, 0x1B):
                self.tainted_hilo = dirty(rs, rt)
            elif fn in (0x11, 0x13):
                self.tainted_hilo = self.tainted_hilo or dirty(rs)
            elif fn in (0x10, 0x12):
                set_reg(rd, self.tainted_hilo or read_pending)
            elif fn == 0x09:
                set_reg(rd, False)                          # JALR link
            elif fn != 0x08:
                set_reg(rd, dirty(rs, rt))
        elif op == 1:
            if rt & 0x10:
                set_reg(31, False)
        elif op == 3:
            set_reg(31, False)
        elif op == 15:
            set_reg(rt, False)
        elif 8 <= op <= 14:
            set_reg(rt, dirty(rs))
        elif op in (16, 18):                                # MFC0/MFC2/CFC2: clean
            set_reg(rt, False) if rs in (0, 2) else None
        elif op == 58:                                      # SWC2: GTE values are clean
            self.tainted_bytes -= touched
        elif 32 <= op <= 38:
            merge = rt if op in (34, 38) else 0
            set_reg(rt, dirty(rs, merge) or bool(touched & self.tainted_bytes))
        elif op in (40, 41, 42, 43, 46):
            if dirty(rs, rt):
                self.tainted_bytes |= touched
            else:
                self.tainted_bytes -= touched

    def clean(self, reg):
        """A register whose value no interrupt can change, and not a pending load."""
        return reg == 0 or (reg not in self.tainted and reg != self.pending())

    def step(self):
        ins = self.cpu.mem.read_word(Memory.translate(self.cpu.pc))
        op = ins >> 26
        touched = self.access_bytes(ins) if 32 <= op <= 46 or op in (50, 58) else set()
        hazards = len(self.cpu.hazards)
        self.cpu.step()
        self.update_taint(ins, len(self.cpu.hazards) > hazards, touched)
        op, fn = ins >> 26, ins & 63
        if op == 0 and fn in (0x18, 0x19, 0x1A, 0x1B):
            self.hilo_busy = True
            self.since_mf = 0
        elif op == 0 and fn in (0x10, 0x12):
            self.hilo_busy = False
            self.since_mf = 0
        else:
            self.since_mf += 1

    def emit_step(self, word):
        """Emit one straight-line instruction and execute it."""
        self.emit(word)
        self.step()
        self.emitted += 1

    def run_to_ep(self, limit=10000):
        for _ in range(limit):
            if self.cpu.pc == self.pc:
                return
            self.step()
        raise CpuError(f"lockstep model did not return to {self.pc:08x}")

    # Operand choice ----------------------------------------------------------------
    def pending(self):
        return self.cpu.ld_reg

    def src(self, avoid=()):
        """A source register; often the target of a load in its delay slot."""
        pending = self.pending()
        if self.hazards and pending and pending not in avoid and self.rng.random() < 0.25:
            return pending
        choices = [r for r in [0] + GENERAL if r not in avoid
                   and (self.hazards or r != pending)]
        return self.rng.choice(choices)

    def dst(self, avoid=()):
        pending = self.pending()
        if pending and pending not in avoid and self.rng.random() < 0.1:
            return pending
        if 0 not in avoid and self.rng.random() < 0.03:
            return 0
        return self.rng.choice([r for r in GENERAL if r not in avoid])

    def value(self):
        roll = self.rng.random()
        if roll < 0.5:
            return self.rng.choice(INTERESTING)
        if roll < 0.75:
            return self.rng.getrandbits(32)
        return self.rng.randrange(-64, 64) & M32

    def imm(self):
        if self.rng.random() < 0.5:
            return self.rng.choice(INTERESTING_IMM)
        return self.rng.getrandbits(16)

    def hilo_write_ok(self):
        return self.hazards or (not self.hilo_busy and self.since_mf >= 2)

    # Instruction builders (each returns one encoded word for the current state) ----
    def alu_r(self, safe_only=False):
        names = list(R_ALU)
        if safe_only:
            names = [n for n in names if n not in ("add", "sub")]
        name = self.rng.choice(names)
        rs, rt, rd = self.src(), self.src(), self.dst()
        if name in ("add", "sub"):
            a, b = s32(self.cpu.r[rs]), s32(self.cpu.r[rt])
            result = a + b if name == "add" else a - b
            if (not -(1 << 31) <= result < (1 << 31)) or not (self.clean(rs) and self.clean(rt)):
                name = "addu" if name == "add" else "subu"
        return r_type(R_ALU[name], rs, rt, rd)

    def alu_i(self, safe_only=False):
        names = list(I_ALU) + ["lui"]
        if safe_only:
            names.remove("addi")
        name = self.rng.choice(names)
        rs, rt, imm = self.src(), self.dst(), self.imm()
        if name == "lui":
            return i_type(15, 0, rt, imm)
        if name == "addi":
            simm = imm - 0x10000 if imm & 0x8000 else imm
            if not -(1 << 31) <= s32(self.cpu.r[rs]) + simm < (1 << 31) or not self.clean(rs):
                name = "addiu"
        return i_type(I_ALU[name], rs, rt, imm)

    def shift(self):
        if self.rng.random() < 0.5:
            name = self.rng.choice(list(SHIFT_FIXED))
            sa = self.rng.choice([0, 1, 31, self.rng.randrange(32)])
            return r_type(SHIFT_FIXED[name], 0, self.src(), self.dst(), sa)
        name = self.rng.choice(list(SHIFT_VAR))
        return r_type(SHIFT_VAR[name], self.src(), self.src(), self.dst())

    def mem_address(self, size, span=4):
        """A base register and offset; span is the bytes the access may touch."""
        base = self.rng.choices(BASES, weights=(4, 4, 2, 3))[0]
        if base == FP:
            low, high = self.rng.choice([SPAD_HOT, SPAD_TOP])
            offset = self.rng.randrange(low, high - span + 1)
        elif self.rng.random() < 0.75:
            offset = self.rng.randrange(0, 64)
        else:
            offset = self.rng.randrange(-DATA_SPAN, DATA_SPAN - span)
        return base, offset & ~(size - 1)

    def load(self):
        name = self.rng.choice(list(LOADS))
        op, size = LOADS[name]
        base, offset = self.mem_address(size)
        return i_type(op, base, self.dst(), offset)

    def store(self):
        name = self.rng.choice(list(STORES))
        op, size = STORES[name]
        base, offset = self.mem_address(size)
        return i_type(op, base, self.src(), offset)

    def lui_ori(self, reg, value):
        return [i_type(15, 0, reg, value >> 16), i_type(13, reg, reg, value & 0xFFFF)]

    def simple(self, safe_only=False, allow_mem=True):
        """One non-control, non-HI/LO instruction."""
        roll = self.rng.random()
        if self.mem and allow_mem:
            roll = 0.0 if roll < 0.6 else 0.25 + (roll - 0.6) / 0.4 * 0.75
        if allow_mem and roll < 0.25:
            return self.load() if self.rng.random() < (0.4 if self.mem else 0.55) else self.store()
        if roll < 0.55:
            return self.alu_r(safe_only)
        if roll < 0.85:
            return self.alu_i(safe_only)
        return self.shift()

    # Constructs ------------------------------------------------------------------
    def construct_simple(self):
        self.emit_step(self.simple())

    def construct_seed_register(self):
        reg = self.dst(avoid=(self.pending(),))
        for word in self.lui_ori(reg, self.value()):
            self.emit_step(word)

    def construct_unaligned(self):
        base, offset = self.mem_address(1, span=4)
        first, second = (offset, offset + 3)
        if self.rng.random() < 0.5:
            reg = self.dst(avoid=(0,))
            pair = (38, 34) if self.rng.random() < 0.5 else (34, 38)   # lwr/lwl order
            self.emit_step(i_type(pair[0], base, reg, first if pair[0] == 38 else second))
            self.emit_step(i_type(pair[1], base, reg, first if pair[1] == 38 else second))
        else:
            reg = self.src()
            self.emit_step(i_type(46, base, reg, first))               # swr
            self.emit_step(i_type(42, base, reg, second))              # swl

    def construct_muldiv(self):
        if not self.hilo_write_ok():
            self.emit_step(self.simple())
            return
        roll = self.rng.random()
        if roll < 0.7:
            fn = self.rng.choice([0x18, 0x19, 0x1A, 0x1B])
            self.emit_step(r_type(fn, self.src(), self.src()))
        else:
            self.emit_step(r_type(self.rng.choice([0x11, 0x13]), self.src()))

    def construct_cache_control(self):
        """Write and read back the cache-control register (inside the CPU)."""
        self.emit_step(i_type(15, 0, K0, CACHE_CONTROL >> 16))                  # lui $k0
        op = self.rng.choice([43, 43, 41, 40])                                   # sw/sh/sb
        self.emit_step(i_type(op, K0, self.src(), (CACHE_CONTROL & 0xFFFF) + self.rng.randrange(0, 4 if op == 40 else 1)))
        self.emit_step(i_type(35, K0, self.dst(), CACHE_CONTROL & 0xFFFF))     # lw

    def construct_irq(self):
        """Raise the bench's interrupt line: lui/ori/sw through $k0 (data bit 0 set)."""
        self.emit_step(i_type(15, 0, K0, 0xBF80))
        self.emit_step(i_type(13, K0, K0, 0x2105))
        self.emit_step(i_type(43, K0, K0, 0xFFFF))                              # sw $k0,-1($k0)

    def construct_cop2(self):
        """A COP2 transfer: GTE registers only ever take clean values."""
        kind = self.rng.choice(["mtc2", "ctc2", "mfc2", "cfc2", "lwc2", "swc2"])
        reg = self.rng.randrange(32)
        if kind in ("mtc2", "ctc2"):
            clean = [r for r in [0] + GENERAL if self.clean(r)]
            rs = 4 if kind == "mtc2" else 6
            self.emit_step((18 << 26) | (rs << 21) | (self.rng.choice(clean) << 16) | (reg << 11))
        elif kind in ("mfc2", "cfc2"):
            rs = 0 if kind == "mfc2" else 2
            self.emit_step((18 << 26) | (rs << 21) | (self.dst() << 16) | (reg << 11))
        else:
            base, offset = self.mem_address(4)
            word = i_type(50 if kind == "lwc2" else 58, base, reg, offset)
            if kind == "lwc2" and self.access_bytes(word) & self.tainted_bytes:
                word = i_type(58, base, reg, offset)                     # SWC2 instead
            self.emit_step(word)

    def construct_mfhilo(self):
        self.emit_step(r_type(self.rng.choice([0x10, 0x12]), rd=self.dst()))

    def delay_slot(self):
        if self.rng.random() < 0.15:
            return 0
        return self.simple()

    def construct_branch(self):
        kind = self.rng.choice(["beq", "bne", "blez", "bgtz", "bltz", "bgez",
                                "bltzal", "bgezal"])
        skip = self.rng.randrange(0, 5)
        branch_pc = self.pc
        target = branch_pc + 8 + 4 * skip
        offset = branch_offset(branch_pc, target)
        clean = [r for r in [0] + GENERAL if self.clean(r)
                 and not (kind.endswith("al") and r == RA)]
        rs = self.rng.choice(clean)
        if kind in ("beq", "bne"):
            rt = self.rng.choice(clean) if self.rng.random() < 0.7 else rs
            word = i_type(4 if kind == "beq" else 5, rs, rt, offset)
        elif kind in ("blez", "bgtz"):
            word = i_type(6 if kind == "blez" else 7, rs, 0, offset)
        else:
            rt = {"bltz": 0, "bgez": 1, "bltzal": 0x10, "bgezal": 0x11}[kind]
            word = i_type(1, rs, rt, offset)
        self.emit_step(word)
        self.emit_step(self.delay_slot())
        self.follow_control()

    def follow_control(self):
        """After a control transfer and its delay slot: skip forward or switch region."""
        if self.cpu.pc == self.pc:
            return
        for region, ep in self.ep.items():
            if region == self.region and ep < self.cpu.pc <= ep + 64:
                while self.pc < self.cpu.pc:
                    self.emit(POISON)
                return
            if region != self.region and self.cpu.pc == ep:
                self.region = region
                return
        raise CpuError(f"control went to {self.cpu.pc:08x}, outside the generated code")

    def construct_jump(self):
        skip = self.rng.randrange(0, 5)
        target = self.pc + 8 + 4 * skip
        self.emit_step(j_type(3 if self.rng.random() < 0.5 else 2, target))
        self.emit_step(self.delay_slot())
        self.follow_control()

    def construct_register_jump(self):
        other = "B" if self.region == "A" else "A"
        far = not self.mem and self.rng.random() < 0.6 and self.ep[other] < (CODE_A_END if other == "A" else CODE_B_END)
        if far:
            target = self.ep[other]
        else:
            target = self.pc + 16 + 4 * self.rng.randrange(0, 5)
        for word in self.lui_ori(K0, target):
            self.emit_step(word)
        if self.rng.random() < 0.5:
            self.emit_step(r_type(0x08, K0))                                  # jr
        else:
            self.emit_step(r_type(0x09, K0, rd=self.dst(avoid=(0, K0))))      # jalr
        self.emit_step(self.delay_slot())
        self.follow_control()

    def construct_loop(self):
        iterations = self.rng.randrange(2, 6)
        body = self.rng.randrange(2, 8)
        raises = self.mem and self.rng.random() < 0.5
        if raises:                                          # $k0 = interrupt port + data bit 0
            for word in self.lui_ori(K0, 0xBF802105):
                self.emit_step(word)
            raises = self.rng.randrange(body)
        else:
            raises = -1
        self.emit_step(i_type(9, 0, LOOP, iterations))
        loop_top = self.pc
        for index in range(body):
            if index == raises:
                self.emit_step(i_type(43, K0, K0, 0xFFFF))                      # sw $k0,-1($k0)
            self.emit_step(self.simple(safe_only=True))
        self.emit_step(i_type(9, LOOP, LOOP, 0xFFFF))                          # addiu -1
        self.emit(i_type(5, LOOP, 0, branch_offset(self.pc, loop_top)))       # bne loop,$0
        self.emit(self.simple(safe_only=True, allow_mem=False))
        self.emitted += 2
        self.run_to_ep()

    # Program -----------------------------------------------------------------------
    def build(self):
        # Reset jump over the interrupt handler, which uses only $k1:
        #   lower the line, read RAM back (the store has reached the bus), return to EPC
        for offset, word in enumerate([j_type(2, CODE_A), 0]):
            self.poke(RESET_PC + 4 * offset, word)
        handler = [i_type(15, 0, K1, 0xBF80), i_type(43, K1, 0, 0x2104),          # sources low
                   i_type(43, K1, 0, 0x1070),                                    # ack I_STAT
                   i_type(15, 0, K1, 0xA000), i_type(35, K1, K1, 0), 0,
                   (16 << 26) | (0 << 21) | (K1 << 16) | (14 << 11), 0,     # mfc0 $k1,EPC
                   r_type(0x08, K1), 0x42000010]                           # jr $k1; rfe
        if self.gte:
            # drop IP0; $25 = EPC, past it if it holds a GTE command (0x4A or 0x4B on top)
            handler = [(16 << 26) | (4 << 21) | (13 << 11),                       # mtc0 $0,Cause
                       (16 << 26) | (25 << 16) | (14 << 11), 0,                   # mfc0 $25,EPC
                       i_type(35, 25, 24, 0), 0,                                  # lw $24,0($25)
                       (24 << 16) | (24 << 11) | (25 << 6) | 2,                   # srl $24,$24,25
                       i_type(14, 24, 24, 0x25),                                  # xori $24,$24,0x25
                       i_type(5, 24, 0, 2), 0,                                    # bne $24,$0,+2
                       i_type(9, 25, 25, 4),                                      # addiu $25,$25,4
                       r_type(0x08, 25), 0x42000010]                              # jr $25; rfe
        for offset, word in enumerate(handler):
            self.poke(HANDLER + 4 * offset, word)
        self.cpu.step()
        self.cpu.step()

        # Random initial data in both windows, in the image and the lockstep memory.
        for base in (DATA0, DATA1):
            for addr in range(base - DATA_SPAN, base + DATA_SPAN, 4):
                self.poke(addr, self.rng.getrandbits(32))

        alias = (DATA0 & 0x1FFFFFFF) | self.rng.choice([0x00000000, 0xA0000000])
        spad = self.rng.choice([SPAD_KUSEG, SPAD_KSEG0])
        for reg, value in ((GP, DATA0), (SP, DATA1), (ALIAS, alias), (FP, spad)):
            for word in self.lui_ori(reg, value):
                self.emit_step(word)
        for reg in GENERAL:
            for word in self.lui_ori(reg, self.value()):
                self.emit_step(word)
        if self.gte:
            self.build_gte()
            return
        # I_MASK = 0x075 (sw $k0,-1($k0) with $k0 = 0xBF801075); SR: CU2, BEV, IM2, IEc
        for word in [i_type(15, 0, K0, 0xBF80), i_type(13, K0, K0, 0x1075),
                     i_type(43, K0, K0, 0xFFFF)]:
            self.emit_step(word)
        for word in self.lui_ori(K0, 0x40400401) + [(16 << 26) | (4 << 21) | (K0 << 16) | (12 << 11)]:
            self.emit_step(word)
        # GTE reset values are undefined; LZCR follows LZCS only once LZCS is written
        self.emit_step(0)
        self.emit_step((18 << 26) | (4 << 21) | (self.rng.choice(GENERAL) << 16) | (30 << 11))
        # The scratchpad's power-up contents are undefined: write every word that loads
        # may read.
        for low, high in (SPAD_HOT, SPAD_TOP):
            for offset in range(low, high, 4):
                self.emit_step(i_type(43, FP, self.rng.choice(GENERAL), offset))

        constructs = [
            (self.construct_simple, 60),
            (self.construct_seed_register, 3),
            (self.construct_unaligned, 3),
            (self.construct_muldiv, 5),
            (self.construct_mfhilo, 5),
            (self.construct_branch, 9),
            (self.construct_jump, 2),
            (self.construct_register_jump, 2),
            (self.construct_loop, 1),
            (self.construct_cache_control, 0.3),
            (self.construct_irq, 1),
            (self.construct_cop2, 4),
        ]
        if self.mem:
            # The instruction cache on, then to main RAM for good
            for word in [i_type(15, 0, K0, CACHE_CONTROL >> 16), i_type(9, 0, 1, 0x800),
                         i_type(43, K0, 1, CACHE_CONTROL & 0xFFFF)]:
                self.emit_step(word)
            for word in self.lui_ori(K0, self.ep["B"]) + [r_type(0x08, K0), 0]:
                self.emit_step(word)
            self.follow_control()
            constructs = [(c, {self.construct_loop: 12, self.construct_cache_control: 0}.get(c, w))
                          for c, w in constructs]
        functions = [c for c, _ in constructs]
        weights = [w for _, w in constructs]
        while self.emitted < self.length:
            self.rng.choices(functions, weights)[0]()

        # Expose HI/LO, then end the test with status 0.
        self.emit_step(r_type(0x10, rd=8))
        self.emit_step(r_type(0x12, rd=9))
        self.emit_step(i_type(15, 0, K0, 0xBF80))
        self.emit_step(i_type(43, K0, 0, 0x2100))
        self.emit(i_type(4, 0, 0, 0xFFFF))                                     # b .
        self.emit(0)
        if not self.cpu.done or self.cpu.status != 0:
            raise CpuError("generated program did not end on the control port")
        if self.cpu.hazards and not self.hazards:
            pc, reg = self.cpu.hazards[0]
            raise CpuError(f"generator emitted a load-delay hazard at {pc:08x} (${reg})")

    # GTE mode ----------------------------------------------------------------------
    GTE_COMMANDS = [0x01, 0x30, 0x06, 0x2D, 0x2E, 0x28, 0x0C, 0x12,                # geometry
                    0x1E, 0x20, 0x1B, 0x3F, 0x13, 0x16, 0x1C, 0x14, 0x29, 0x10,    # colour
                    0x2A, 0x11, 0x3D, 0x3E]
    GTE_RESULTS = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 18, 19, 20, 21, 22, 24, 25, 26, 27]

    def gte_value(self, index):
        """A random value for GTE register index (0-31 data, 32-63 control)."""
        rng = self.rng
        if index in (37, 38, 39, 45, 46, 47, 53, 54, 55) and rng.random() < 0.3:
            # TR/BK/FC near +-2^31: TR * 4096 plus the products crosses 2^43
            return (rng.choice([0x7FFF0000, -0x80000000]) + rng.randrange(0x10000)) & M32
        if rng.random() < 0.5:
            return rng.getrandbits(32)
        def half(limit):
            return rng.randrange(-limit, limit + 1) & 0xFFFF
        def pair(limit):
            return (half(limit) << 16) | half(limit)
        if index in (0, 2, 4):                            # VXY
            return pair(0x1000)
        if index == 8:                                    # IR0, a depth-cue weight
            return rng.randrange(0x1001)
        if index in (9, 10, 11):                          # IR: half as normals, half colours
            return half(0x1000) if rng.random() < 0.5 else rng.randrange(0x100) << 4
        if index in (6, 20, 21, 22):                      # RGBC, RGB0-2
            return rng.getrandbits(32)
        if index in (45, 46, 47, 53, 54, 55) and rng.random() < 0.5:
            return rng.randrange(0x1000)                  # BK, FC as colours (x16)
        if index in (1, 3, 5):                            # VZ
            return half(0x2000)
        if index in (12, 13, 14):                         # SXY
            return pair(0x400)
        if 16 <= index <= 19:                             # SZ
            return rng.randrange(0x10000)
        if index in (32, 33, 34, 35, 36, 40, 41, 42, 43, 44, 48, 49, 50, 51, 52):
            return pair(0x1000)                           # matrix elements
        if index in (37, 38, 39, 45, 46, 47, 53, 54, 55):   # TR, BK, FC
            return rng.randrange(-0x10000, 0x10000) & M32
        if index in (56, 57):                             # OFX, OFY
            return rng.randrange(-0x2000000, 0x2000000) & M32
        if index == 58:                                   # H
            return rng.randrange(0x80, 0x800)
        if index in (59, 61, 62):                         # DQA, ZSF3, ZSF4
            return half(0x1000)
        return rng.randrange(-0x1000000, 0x1000000) & M32    # DQB

    def build_gte(self):
        # Cause clear; SR: CU2, BEV, IM0 (software interrupt 0), IEc
        self.emit_step((16 << 26) | (4 << 21) | (13 << 11))
        for word in self.lui_ori(K0, 0x40400101) + [(16 << 26) | (4 << 21) | (K0 << 16) | (12 << 11), 0]:
            self.emit_step(word)
        inputs = list(range(0, 7)) + list(range(8, 15)) + list(range(16, 23)) + list(range(32, 63))
        while self.emitted < self.length:
            for index in self.rng.sample(inputs, self.rng.randrange(4, 16)):
                for word in self.lui_ori(1, self.gte_value(index)):
                    self.emit_step(word)
                rs = 4 if index < 32 else 6
                self.emit_step((18 << 26) | (rs << 21) | (1 << 16) | ((index & 31) << 11))
            if self.rng.random() < 0.5:                  # an interrupt a few instructions on
                self.emit_step(i_type(13, 0, K0, 0x100))
                self.emit_step((16 << 26) | (4 << 21) | (K0 << 16) | (13 << 11))
                for _ in range(self.rng.randrange(5)):
                    self.emit_step(0)
            for _ in range(self.rng.choice([1, 1, 2, 4])):
                opcode = self.rng.choice(self.GTE_COMMANDS)
                fields = self.rng.getrandbits(25) & ~0x3F
                self.emit_step((18 << 26) | (1 << 25) | fields | opcode)
            for index in self.GTE_RESULTS:
                self.emit_step((18 << 26) | (0 << 21) | (2 << 16) | (index << 11))
            self.emit_step((18 << 26) | (2 << 21) | (2 << 16) | (31 << 11))
            self.emit_step(0)
        self.emit_step(i_type(15, 0, K0, 0xBF80))
        self.emit_step(i_type(43, K0, 0, 0x2100))
        self.emit(i_type(4, 0, 0, 0xFFFF))
        self.emit(0)

    def write(self, out):
        write_hex(f"{out}.bios.hex", self.image.bios)
        write_hex(f"{out}.ram.hex", self.image.ram)


def write_hex(path, array):
    """Write the nonzero runs of a byte array as $readmemh words with @ addresses."""
    with open(path, "w", encoding="ascii") as handle:
        expect = None
        for index in range(len(array) // 4):
            word = int.from_bytes(array[4 * index:4 * index + 4], "little")
            if word == 0:
                continue
            if index != expect:
                handle.write(f"@{index:x}\n")
            handle.write(f"{word:08x}\n")
            expect = index + 1


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--length", type=int, default=2000,
                        help="approximate number of generated instructions")
    parser.add_argument("--out", required=True, help="output prefix")
    parser.add_argument("--no-hazards", action="store_true",
                        help="avoid load-delay hazards and overlapping HI/LO writes")
    parser.add_argument("--gte", action="store_true", help="GTE command programs")
    parser.add_argument("--mem", action="store_true", help="dense loads and stores, from the cache")
    args = parser.parse_args()
    generator = Generator(args.seed, args.length, hazards=not args.no_hazards, gte=args.gte,
                          mem=args.mem)
    generator.build()
    generator.write(args.out)
    print(f"seed {args.seed}: {generator.emitted} instructions emitted, "
          f"{generator.cpu.steps} executed, {len(generator.cpu.hazards)} load-delay hazards")


if __name__ == "__main__":
    main()
