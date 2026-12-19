#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""PS1 CPU reference interpreter (R3000A, MIPS I integer subset) and trace checker.

This is the Gate 1 and Gate 3 reference model for the PS1 unit. It executes a program
image the way the PlayStation's R3000A (LSI CW33300) does, as DuckStation's interpreter
models it (src/core/cpu_core.cpp), and writes the same event trace as the RTL benches
(hvl/ps1_cpu_trace_monitor.sv):

    I <pc> <instr>         an instruction executed (or faulted), in program order; a
                           faulting instruction fetch has "--------" for the word
    R <reg> <value>        a general-purpose register write (never $0), in program order
    S <word> <be> <data>   a store on the bus: physical word address, byte enables, and
                           the data with disabled lanes zeroed
    X <code> <bd> <epc> <badvaddr>
                           an exception was taken: Cause.ExcCode, Cause.BD, EPC and
                           BadVAddr after entry

R3000A behavior that the model follows:
  * Load delay slot: the instruction after a load reads the register's old value.
    LWL/LWR forward a pending load of their own rt, so an LWL/LWR pair works back to back.
    The delay-slot instruction cancels a pending load to a register it writes.
  * DIV by zero: LO = -1 if rs >= 0 else +1, HI = rs.  DIVU by zero: LO = 0xFFFFFFFF,
    HI = rs.  DIV 0x80000000 / -1: LO = 0x80000000, HI = 0.
  * BLTZAL/BGEZAL write $31 whether or not the branch is taken. Every REGIMM rt is a
    branch: rt bit 0 selects GEZ, and only rt = 10h/11h link (DuckStation).
  * Fields an instruction does not use are ignored (psx-spx: unused bits "do not
    necessarily trigger exceptions"); only the N/A function codes raise RI.
  * A MULT/DIV result is available at once (DuckStation), so a later MULT, DIV, MTHI or
    MTLO replaces it even while the hardware would still be computing it.
  * kuseg, kseg0 and kseg1 all map to physical = vaddr & 0x1FFFFFFF (no TLB); kseg2 is
    not translated.
  * There is no data cache: every data access reaches memory, except the 1 KB scratchpad
    (physical 0x1F800000, through kuseg and kseg0 only) and the cache-control register
    (0xFFFE0130), which are inside the CPU and never appear on the bus.

COP0 (Gate 3): SR, Cause, EPC, BadVAddr and PRId (0x00000002). MTC0 writes SR through
the mask 0xF27FFF3F and only Cause.IP0/IP1; BadVAddr, EPC and PRId ignore writes. MFC0
has a delay slot like a load. Exceptions: interrupt, AdEL, AdES, Syscall, Break, RI,
CpU (COP0 in user mode without CU0, COP1/COP3, and COP2 without CU2) and Ov, with EPC
pointing at the branch and Cause.BD set when the faulting or interrupted instruction is
in a branch delay slot, taken or not; the vector is 0xBFC00180 with SR.BEV set, else
0x80000080; a load in its delay slot completes. User mode (SR.KUc) cannot reach
addresses at or above 0x80000000. Cause.BT (bit 30) is set when the instruction was in
the delay slot of a taken branch, and TAR (r6) then takes the branch target (psx-spx).

COP0 debug registers (psx-spx "COP0 - Debug Registers"; DuckStation cpu_core.cpp): BPC
(r3), BDA (r5), BDAM (r9) and BPCM (r11) read and write in full, DCIC (r7) through the
mask 0xFF80F03F. An execution breakpoint matches an instruction when DCIC.DE, DCIC.PCE
and DCIC.KD (kernel address) or DCIC.UD (user address, bit 31 clear) are set, BPCM is
not 0 and ((PC ^ BPC) & BPCM) == 0; a data breakpoint matches a load or store likewise
with DCIC.DAE, DCIC.DR or DCIC.DW, BDA and BDAM. A match sets DCIC.DB and DCIC.PC (or
DCIC.DA and DCIC.R or DCIC.W); with DCIC.TR set it also takes a Break exception
(ExcCode 9) at 0x80000040 (0xBFC00140 with SR.BEV) before the instruction runs. An
execution match is checked first; an address error on the access wins over a data
trap (the status bits are still set). The trace break (DCIC.TE; psx-spx gives no
timing, so this follows the RTL's stated choice): the instruction after the delay slot
of a taken branch or jump (its target) is a trace event; with DE, TE and KD or UD (by
the target's bit 31) it sets DCIC.T and DB, and with TR it traps before the target runs
(EPC = the target). An exception drops a pending event (an interrupt at the target, a
faulting delay slot). The jump-redirection bits (12-13) are not modeled. MFC0 or
MTC0 with r0-r2, r4 or r10 is Reserved Instruction; r16-r31 read 0, ignore writes
and are reachable in user mode without CU0 (psx-spx: they read "garbage").

Interrupt controller: I_STAT (0x1F801070) latches rising edges of eleven source lines
and a written 0 bit acknowledges; I_MASK (0x1F801074) enables them; Cause.IP2 is set
while I_STAT and I_MASK share a bit. Bits 11-31 read as 0; a sub-word write leaves the
other lanes' bits alone. The benches drive the source lines from their interrupt port.

When an interrupt is taken depends on the hardware's timing, which an instruction-level
model cannot know, so interrupts are replayed: the caller passes the instruction counts
at which the RTL took them (interrupt_points, with replay_interrupts set), the model
takes each one there, checks it was pending and enabled, and records how many
instructions late it was (irq_latency). Without replay the model takes an interrupt as
soon as it is pending and enabled, as DuckStation does.
An interrupt taken at a GTE command finds it run, as on the R3000A: EPC points at the
command, and the PS1's BIOS returns past it. (mips32_1 takes the interrupt at the next
instruction instead; one that killed the command would mismatch here.)
An interrupt that the model saw pending and enabled but that the RTL never took before
it went away is recorded in irq_missed.

Root counters (0x1F801100 + 0x10*n: count, mode, target), per hdl/ps1_timers.sv's
header (psx-spx, with DuckStation's choices): each is stepped one system-clock edge at
a time. What a counter reads depends on the cycle, so the RTL trace's T records give
the cycle of every access to the counters, the interrupt controller and the bench's
GPU-timing port, and its Q records the cycle of every interrupt taken; the model steps
the counters to that edge first (stamps, interrupt_cycles). An interrupt line that
rises at edge e sets its I_STAT bit at edge e + 1, as ps1_irq latches it. The
counters see the GPU's hblank, vblank and dot clock as they stood after the previous
edge, or the port's lines, which change for them two edges after the store's cycle.
Without an RTL trace (stamps None) the counters and the GPU cannot be accessed.

GPU (display control and video timing, per hdl/ps1_gpu.sv's header): GP0 E1h-E6h and
1Fh, GP1 00h-09h and the GPU-info commands 10h-1Fh, GPUSTAT (an idle v2 GPU), and the
video timing, stepped with the counters (Bus): 715909 or 709379 GPU ticks per 451584
system clocks, 3413 or 3406 ticks per line, 263 or 314 lines (one fewer in the odd
interlaced field), fixed hblank, vblank from GP1(07h)'s Y2 to Y1, the dot clock by
width. VBLANK (I_STAT bit 0) latches vblank's rise and I_STAT bit 1 the GPU interrupt.
GP0 words go through the same 16-word FIFO and executor as ps1_gpu.sv, at the same
cycles (one word or pixel per cycle, two per copied pixel), into a 1024 x 512 VRAM:
fill (02h), CPU-to-VRAM (A0h), VRAM-to-CPU through GPUREAD (C0h), copy (80h), and flat
rectangles (60h-7Bh, untextured: offset, drawing area, mask, semi-transparency), and flat
and Gouraud triangles and quads (20h-23h, 28h-2Bh, 30h-33h, 38h-3Bh), whose row spans the
model takes from exact fractions (ceil of each edge's crossing) where ps1_gpu.sv walks its
edges in integers, and whose colour it evaluates in closed form at every pixel where
ps1_gpu.sv steps it; and textured rectangles (64h-7Fh), with the same CLUT cache;
the other drawing commands only take their parameter words.

Instruction cache (the only cache): 4 KB, 256 lines of four words, used for fetches
through kuseg and kseg0 while cache-control bit 11 is set; tags are physical address
bits 31:12. The model fills only the word fetched, so it predicts a stale hit only for a
word the program has executed. With SR.IsC set, stores other than to kseg2 change no
memory and appear on no bus: with cache-control bit 2 (tag test) set a store invalidates
the line its address selects, otherwise it writes that word of the line's data
(DuckStation; ps1_cpu ignores such data writes, so no program relies on them).

COP2 (Gate 4, register transfers only): MFC2/CFC2 (delayed like loads), MTC2/CTC2,
LWC2 and SWC2 reach the GTE's 32 data and 32 control registers while SR.CU2 is set, with
DuckStation's rules: VZ0-2, IR0-3 and control RT33, L33, LB3, H, DQA, ZSF3, ZSF4 are
stored sign-extended from 16 bits (H reads back sign-extended, as on the hardware);
OTZ and SZ0-3 zero-extended; a write to SXYP pushes the SXY FIFO and a read returns
SXY2; a write to IRGB sets IR1-3 from its 5-bit fields times 0x80, and IRGB and ORGB
both read IR1-3 divided by 0x80 and saturated to 0-31; a write to LZCS sets LZCR to its
count of leading sign bits; ORGB and LZCR ignore writes; FLAG keeps bits 12-30 and reads
bit 31 as the OR of bits 30-23 and 18-13.

GTE commands (psx-spx): all 22 (RTPS, RTPT, NCLIP, AVSZ3, AVSZ4, SQR, OP, MVMVA, NCS,
NCT, NCCS, NCCT, NCDS, NCDT, CC, CDP, DCPL, DPCS, DPCT, INTPL, GPF, GPL). MVMVA's bugged
cv=2 (FC) translation follows DuckStation: each row checks FC << 12 plus its first
product against 44 bits and sets IR's saturation flag from it (lm=0), then writes MAC and
IR from the other two products alone, as psx-spx describes the result. The colour commands are built from psx-spx's shared steps
(light matrix, colour matrix with BK, RGB multiply, depth cue toward FC, colour FIFO
push of MAC >> 4 saturated to 0-255 with CODE), as DuckStation composes them; the depth
cue's first step saturates IR with lm=0, and DPCT reads RGB0 afresh for each of its
three passes. Choices where psx-spx leaves room, as DuckStation
resolves them as far as known: each MAC1-3 accumulation step is checked against the
44-bit range (-2^43..2^43-1, FLAG bits 27-25 / 30-28) and wrapped to 44 bits; MAC0 is
checked against 32 bits (FLAG 15/16); shifts are arithmetic; RTPS sets IR3's flag from
MAC3 >> 12 with lm=0 but stores IR3 with lm; SX2/SY2/IR0/OTZ saturate the 64-bit
result before truncation; RTPT computes MAC0/IR0 (depth cueing) for the last vertex
only; the division is the hardware's UNR algorithm. An interrupt taken at a GTE command
kills it and RFE runs it again; the hardware runs the command and points EPC at it, and
the BIOS handler then skips it (open until BIOS bring-up).

R3010 FPA (--fpa; r3010_ref.py), for mips32_1's R3000A mode with FPU_ENABLE = 1 (a PS1
has none): MFC1, CFC1 (delayed like a load), MTC1, CTC1, LWC1, SWC1, BC1F/BC1T and the
single-precision operations; its interrupt is Cause.IP5, taken at the operation that
raises it when SR lets IP5 in.

R3000 TLB (--tlb; r3000_tlb_ref.py), for mips32_1's R3000A mode with TLB_ENABLE = 1 (a
PS1 has none): kuseg and kseg2 mapped, Index, Random, EntryLo, Context and EntryHi,
TLBR, TLBWI, TLBWR and TLBP, Mod/TLBL/TLBS (a kuseg miss at the UTLB vector) and SR.TS.
Random comes from the RTL trace's W records.

Not modeled: GTE commands, the DCIC jump-redirection break, the TLB
instructions without --tlb, loads with SR.IsC set, and the rest of kseg2 without
--tlb: the interpreter stops with an error.

Every read of a load's target by the instruction in its delay slot is recorded as a
load-delay hazard. ps1_cpu implements the delay slot, so hazards are exercised, not
avoided; `--hazards error` makes them fatal for checking a core that interlocks.

Memory map (physical), matching the trace bench:
  0x00000000-0x007FFFFF  2 MB main RAM, mirrored four times
  0x1FC00000-0x1FC7FFFF  512 KB BIOS (read-only)
  0x1F802100             test-bench control port: a word store ends the run, and the
                         stored value is the program's status (0 = pass)
  0x1F801070, 0x1F801074 interrupt controller: I_STAT, I_MASK
  0x1F801080-0x1F8010FF  DMA controller, per hdl/ps1_dma.sv: the registers, and each
                         transfer worked out by the model and applied at the edges the
                         RTL trace's B (a segment begins), D (a device transfer, with its
                         data) and C (a channel's end) records give; the CPU runs between
                         segments, so a program reads the registers to see a transfer
                         is over before it reads the transfer's RAM
  0x1F801100-0x1F80112F  root counters 0-2
  0x1F802108             test-bench GPU-timing port: a word store with bit 3 set drives
                         the timers' hblank, vblank and dot clock from bits 0-2 in
                         place of the GPU's; bit 3 clear gives them back
  0x1F802104             test-bench interrupt port: bits 10:0 of a word store drive the
                         interrupt controller's source lines
  0x1F801040-0x1F80105F  controller ports (hdl/ps1_io.sv) with no transfer running: the
                         registers JOY_MODE, JOY_CTRL and JOY_BAUD, a byte held while
                         TXEN is off, the reset bit. A program that starts a byte, sets an
                         interrupt enable, or reads JOY_STAT with a baud rate set (the
                         running timer) is refused: hvl/ps1_io_tb.sv covers those. SIO1 is
                         a stub that reads 0 and drops writes
  0x1F801810, 0x1F801814 GPU: GP0/GPUREAD and GP1/GPUSTAT, display control and video
                         timing per hdl/ps1_gpu.sv (no drawing yet)
  0x1F801800-0x1F801803  CD-ROM: index/status, parameter FIFO count, interrupt enable
                         and flags, per hdl/ps1_cdrom.sv. A read repeats the register of
                         its first byte; in a write each enabled lane is an access to that
                         offset's register, with the index from before. Commands are
                         refused: hvl/ps1_cdrom_tb.sv covers those
  0x1F801C00-0x1F801FFF  SPU: per hdl/ps1_spu.sv (24 ADPCM voices, reverb, IRQ9), stepped
                         with the other timed devices; its audio samples are compared
                         with the RTL's A records. Lanes 0-1 are the halfword at +0,
                         lanes 2-3 the one at +2
Inside the CPU (no bus traffic):
  0x1F800000-0x1F8003FF  scratchpad
  0xFFFE0130             cache-control register (stored and read back)
"""

import argparse
import collections
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from r3010_ref import R3010  # noqa: E402
from r3000_tlb_ref import R3000Tlb, TlbFault, mapped  # noqa: E402

M32 = 0xFFFFFFFF
RESET_PC = 0xBFC00000
RAM_SIZE = 2 * 1024 * 1024
RAM_MIRROR_END = 0x00800000
BIOS_BASE = 0x1FC00000
BIOS_SIZE = 512 * 1024
TB_CTRL = 0x1F802100
TB_IRQ = 0x1F802104
I_STAT = 0x1F801070
I_MASK = 0x1F801074
SR_WRITE_MASK = 0xF27FFF3F
CAUSE_WRITE_MASK = 0x00000300
PRID = 0x00000002
DCIC_WRITE_MASK = 0xFF80F03F
EXC_INT, EXC_ADEL, EXC_ADES, EXC_SYS, EXC_BP, EXC_RI, EXC_CPU, EXC_OV = 0, 4, 5, 8, 9, 10, 11, 12
SCRATCHPAD = 0x1F800000
SCRATCHPAD_SIZE = 1024
CACHE_CONTROL = 0xFFFE0130
TIMER_BASE = 0x1F801100
TIMER_TOP = 0x1F80112F
TB_GPU = 0x1F802108
JOY_BASE = 0x1F801040
JOY_TOP = 0x1F80105C                                      # the last SIO1 word
GPU_GP0 = 0x1F801810
GPU_GP1 = 0x1F801814
CDROM = 0x1F801800
SPU_BASE = 0x1F801C00
SPU_TOP = 0x1F801FFC
SPUCNT_HALF = 0x1AA >> 1                 # halfword indices in the SPU window
SPUSTAT_HALF = 0x1AE >> 1

REG_NAMES = ["zero", "at", "v0", "v1", "a0", "a1", "a2", "a3",
             "t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7",
             "s0", "s1", "s2", "s3", "s4", "s5", "s6", "s7",
             "t8", "t9", "k0", "k1", "gp", "sp", "fp", "ra"]


class CpuError(Exception):
    """Behavior the model does not cover (COP2, unmapped address, ...)."""


class Trap(Exception):
    """An exception the CPU takes: raised while executing, handled by Cpu.step."""

    def __init__(self, code, badvaddr=None, ce=0, debug=False, tlb=False, utlb=False):
        super().__init__(code)
        self.code = code
        self.badvaddr = badvaddr
        self.ce = ce
        self.debug = debug               # a COP0 breakpoint: the debug vector
        self.tlb = tlb                   # Mod/TLBL/TLBS: Context and EntryHi too
        self.utlb = utlb                 # ...a kuseg miss: the UTLB vector


def s16(value):
    value &= 0xFFFF
    return value - 0x10000 if value & 0x8000 else value


def s32(value):
    value &= M32
    return value - (1 << 32) if value & 0x80000000 else value


#--------------------------------------------------------------------------------------
# Memory
#--------------------------------------------------------------------------------------
class Memory:
    def __init__(self):
        self.ram = bytearray(RAM_SIZE)
        self.bios = bytearray(BIOS_SIZE)

    def load_hex(self, path, region):
        """Load a $readmemh-style word file (one word per line, optional @word-address)."""
        target = self.bios if region == "bios" else self.ram
        index = 0
        with open(path, encoding="ascii") as handle:
            for line in handle:
                line = line.split("//")[0].strip()
                if not line:
                    continue
                for token in line.split():
                    if token.startswith("@"):
                        index = int(token[1:], 16)
                        continue
                    word = int(token, 16)
                    offset = index * 4
                    if offset + 4 > len(target):
                        raise CpuError(f"{path}: word {index:#x} is outside the {region}")
                    target[offset:offset + 4] = word.to_bytes(4, "little")
                    index += 1

    @staticmethod
    def translate(vaddr):
        if vaddr >= 0xC0000000:
            return vaddr
        return vaddr & 0x1FFFFFFF

    def _region(self, phys):
        if phys < RAM_MIRROR_END:
            return self.ram, phys & (RAM_SIZE - 1)
        if BIOS_BASE <= phys < BIOS_BASE + BIOS_SIZE:
            return self.bios, phys - BIOS_BASE
        raise CpuError(f"unmapped physical address {phys:08x}")

    def read_word(self, phys):
        array, offset = self._region(phys & ~3)
        return int.from_bytes(array[offset:offset + 4], "little")

    def write_word(self, phys, data, byte_enable):
        array, offset = self._region(phys & ~3)
        if array is self.bios:
            raise CpuError(f"store to BIOS address {phys:08x}")
        for lane in range(4):
            if byte_enable & (1 << lane):
                array[offset + lane] = (data >> (8 * lane)) & 0xFF


#--------------------------------------------------------------------------------------
# Root counters
#--------------------------------------------------------------------------------------
def sext(value, bits):
    """Sign-extend the low bits of value."""
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


def blend(back, front, mode):
    """GPU semi-transparency on 5-bit channels: B/2+F/2, B+F, B-F, B+F/4, clamped."""
    out = 0
    for shift in (0, 5, 10):
        b, f = (back >> shift) & 0x1F, (front >> shift) & 0x1F
        r = ((b + f) >> 1, b + f, b - f, b + (f >> 2))[mode]
        out |= min(max(r, 0), 31) << shift
    return out


def lane_merge(old, data, byte_enable):
    """A write to a halfword register: the enabled low lanes of data replace old's."""
    mask = (0xFF if byte_enable & 1 else 0) | (0xFF00 if byte_enable & 2 else 0)
    return (old & ~mask) | (data & mask)


class Timer:
    """One root counter between two system-clock edges."""

    def __init__(self):
        self.count = 0
        self.mode = 0                    # bits 0-9 as written
        self.target = 0
        self.reached_target = False      # mode bit 11
        self.reached_max = False         # mode bit 12
        self.intf = True                 # mode bit 10; False while an interrupt is requested
        self.irq_done = False            # an interrupt was raised since the mode write
        self.hold = False                # the next edge does not count
        self.zero = False                # reached the target with ZRET: 0 at the next edge

    def mode_word(self):
        return (self.mode | (int(self.intf) << 10) | (int(self.reached_target) << 11)
                | (int(self.reached_max) << 12))


class Timers:
    """The three root counters, one system-clock edge at a time (Bus steps them).

    Edges are numbered from reset, as the trace monitor numbers its T and Q records,
    and "at cycle c" means just before edge c."""

    def __init__(self):
        self.timers = [Timer() for _ in range(3)]
        self.last = (0, 0, 0)            # hblank, vblank, dot at the previous edge

    def read(self, phys):
        index, reg = (phys >> 4) & 3, (phys >> 2) & 3
        if reg == 3:
            return 0
        timer = self.timers[index]
        return (timer.count, timer.mode_word(), timer.target)[reg]

    def step(self, edge, levels, rises, access=None):
        """Apply edge with these input levels (hblank, vblank, dot); access is
        (phys, write) with write None for a read or (data, byte_enable)."""
        hblank, vblank, dot = levels
        if access:
            phys, write = access
            access = ((phys >> 4) & 3, (phys >> 2) & 3, write)
        last_hblank, last_vblank, last_dot = self.last
        for n, t in enumerate(self.timers):
            reg, write = None, None
            if access and access[0] == n:
                reg, write = access[1], access[2]
            if write and not write[1] & 3:          # no lane of the low halfword
                reg, write = None, None
            wr_count = write is not None and reg == 0
            wr_mode = write is not None and reg == 1
            wr_target = write is not None and reg == 2
            rd_mode = reg == 1 and write is None

            if n == 0:
                gate, rise, fall = hblank, hblank and not last_hblank, last_hblank and not hblank
                ext, use_ext = dot and not last_dot, t.mode & 0x100
            elif n == 1:
                gate, rise, fall = vblank, vblank and not last_vblank, last_vblank and not vblank
                ext, use_ext = hblank and not last_hblank, t.mode & 0x100
            else:
                gate = rise = fall = False
                ext, use_ext = edge % 8 == 0, t.mode & 0x200    # free-running divider

            mode = t.mode
            run, sync_zero = True, False
            if t.mode & 1:
                sync = (t.mode >> 1) & 3
                if n == 2:
                    run = sync in (1, 2)
                elif sync == 0:                 # pause while the gate is high
                    run = not gate
                elif sync == 1:                 # zero as the gate falls
                    sync_zero = fall
                elif sync == 2:                 # zero as it rises, count while it is high
                    run, sync_zero = gate, rise
                else:                           # count while high, then run freely
                    run = gate
                    if fall:
                        mode &= ~1
            tick = run and (ext if use_ext else True)

            count, hold, zero = t.count, False, False
            target_hit = max_hit = False
            if wr_mode:
                mode = lane_merge(t.mode, write[0], write[1]) & 0x3FF
                count, hold = 0, True
                target_hit = t.target == 0
            elif wr_count:
                count, hold = lane_merge(t.count, write[0], write[1]) & 0xFFFF, True
            elif t.zero:
                count, hold = 0, True
            elif sync_zero:
                count = 0
            elif not t.hold and tick:
                max_hit = t.count == 0xFFFF
                count = (t.count + 1) & 0xFFFF
                target_hit = count == t.target
                zero = target_hit and bool(t.mode & 8) and 0 < t.target < 0xFFFF
            target = lane_merge(t.target, write[0], write[1]) & 0xFFFF if wr_target else t.target

            if wr_mode:
                fire = target_hit and bool(mode & 0x10)
                irq_done, intf = fire, not fire
            else:
                fire = (((target_hit and bool(t.mode & 0x10)) or (max_hit and bool(t.mode & 0x20)))
                        and (not t.irq_done or bool(t.mode & 0x40)))
                irq_done = t.irq_done or fire
                intf = (t.intf != fire) if t.mode & 0x80 else not fire
            if t.intf and not intf:
                rises.append((edge, 4 + n))

            t.reached_target = (t.reached_target and not rd_mode) or target_hit
            t.reached_max = (t.reached_max and not rd_mode) or max_hit
            t.count, t.mode, t.target = count, mode, target
            t.hold, t.zero, t.intf, t.irq_done = hold, zero, intf, irq_done
        self.last = levels


class Gpu:
    """ps1_gpu's display control and video timing (see its header), one edge at a time."""

    DEN = 451584
    NUM = (715909, 709379)               # GPU ticks per system clock, over DEN: NTSC, PAL
    LINE = (3413, 3406)                  # GPU ticks per scanline
    FRAME = (263, 314)                   # scanlines per frame
    HBLANK_START = (3288, 3300)          # hblank: ticks before 488 and from these on
    DIVIDERS = (10, 8, 5, 4)             # dot clock: 256, 320, 512, 640 wide (368: 7)

    # Executor states, as in ps1_gpu.sv
    (IDLE, PARAM, SETUP, FILL, WRITE_LO, WRITE_HI, READ_A, READ_B, READ_C, READ_W,
     COPY_R, COPY_W, LSETUP, RECT_R, RECT_W, PREP, EDGE0, EDGE1, EDGE2, ROW, STEP,
     GRAD, CLUT, TEX_A, TEX_B, TEX_W, LDIV, LPIX, LNEXT, LNEXTV) = range(30)
    BUSY = (FILL, COPY_R, COPY_W, READ_A, READ_B, READ_C, READ_W, RECT_R, RECT_W, PREP, EDGE0,
            EDGE1, EDGE2, ROW, STEP, GRAD, CLUT, TEX_A, TEX_B, TEX_W, LSETUP, LDIV, LPIX)
    LINE_DIV_CYCLES = 46                 # ps1_gpu.sv's line divider, per division
    DITHER = ((-4, 0, -3, 1), (2, -2, 3, -1), (-3, 1, -4, 0), (3, -1, 2, -2))
    READING = (READ_A, READ_B, READ_C, READ_W)

    def __init__(self):
        self.reset_registers()
        self.gpuread = 0
        self.vram_2mb = 0
        self.vram = [0] * (1024 * 512)
        self.vram_rdat = 0
        self.fifo = [0] * 16
        self.cmd = self.pidx = 0
        self.params = [0] * 11
        self.shaded = self.tex = self.c0 = self.grad_wait = 0
        self.shade = None                        # origin colour, x, y and gradients
        self.raw = self.u0 = self.v0 = self.clut = self.cl_idx = self.texw = 0
        self.tex_hold = False                # texw holds the current pixel's texel
        self.clut_mem = [0] * 256                # the CLUT cache
        self.clut_rdat = 0
        self.tri = self.poly = 0
        self.verts = None                        # the triangle being drawn, y-sorted
        self.row = 0
        self.color = self.x0 = self.y0 = self.sx0 = self.sy0 = 0
        self.width = self.cx = self.cy = self.left = self.hi = self.rd_lo = 0
        self.polyline = self.is_line = self.semi = 0
        self.la = self.lb = self.lca = self.lcb = 0     # segment vertex words and colours
        self.lcur = self.lstep = None                    # [x, y, r, g, b] and their steps
        self.lleft = self.lwait = self.lrgb = 0
        self.frac, self.tick, self.line, self.field = 0, 0, 16, 0
        self.vblank, self.hblank, self.dot = 0, 1, 0

    def reset_registers(self):
        self.draw_mode = self.tex_window = self.area_tl = self.area_br = 0
        self.offset = self.mask = self.irq = self.dma_dir = 0
        self.display_off = 1
        self.disp_x = self.disp_y = 0
        self.h1, self.h2, self.v1, self.v2 = 0x200, 0xC00, 0x010, 0x100
        self.mode = 0
        self.dot_phase = 0
        self.flush()

    def flush(self):
        """Empty the GP0 FIFO, stop the command and the CLUT cache (GP1 00h, 01h)."""
        self.rptr = self.wptr = self.count = 0
        self.state = self.IDLE
        self.edge_half = 0
        self.clut_valid = self.clut_8bit = self.clut_cached = 0

    # Textures ---------------------------------------------------------------------------
    def tmode(self):
        return (self.draw_mode >> 7) & 3

    def clut_size(self):
        return 256 if self.tmode() == 1 else 16

    def clut_needs_load(self):
        mode = self.tmode()
        return mode < 2 and (not self.clut_valid or self.clut != self.clut_cached
                             or (mode == 1 and not self.clut_8bit))

    def texel_uv(self):
        """The windowed texel coordinate of the current pixel: a rectangle's steps from its
        first texel (flipped by E1h bits 12-13), a polygon's is interpolated."""
        dm, win = self.draw_mode, self.tex_window
        if self.poly:
            x = (self.x0 + self.cx) & 0x3FF
            u, v = self.attr(3, x, self.row), self.attr(4, x, self.row)
        else:
            u = (self.u0 - self.cx if dm & 0x1000 else self.u0 + self.cx) & 0xFF
            v = (self.v0 - self.cy if dm & 0x2000 else self.v0 + self.cy) & 0xFF
        mx, my, ox, oy = win & 0x1F, (win >> 5) & 0x1F, (win >> 10) & 0x1F, (win >> 15) & 0x1F
        u = (u & ~(mx << 3) & 0xFF) | ((ox & mx) << 3)
        v = (v & ~(my << 3) & 0xFF) | ((oy & my) << 3)
        return u, v

    def texel_addr(self):
        u, v = self.texel_uv()
        xbase, ybase = (self.draw_mode & 0xF) * 64, ((self.draw_mode >> 4) & 1) * 256
        x = xbase + (u >> 2 if self.tmode() == 0 else u >> 1 if self.tmode() == 1 else u)
        return ((ybase + v) & 0x1FF) * 1024 + (x & 0x3FF)

    def tex_color(self, texel, x, y):
        """Unless raw, ((texel * colour) >> 4 plus the dither offset) >> 3 per channel,
        clamped; bit 15 kept. The colour is the command's, or interpolated on a shaded
        polygon; polygons are dithered with E1h bit 9, rectangles never."""
        if self.raw:
            return texel
        d = self.DITHER[y & 3][x & 3] if self.poly and self.draw_mode & 0x200 else 0
        out = texel & 0x8000
        for c in range(3):
            t = (texel >> (5 * c)) & 0x1F
            col = self.attr(c, x, y) if self.poly and self.shaded else (self.c0 >> (8 * c)) & 0xFF
            out |= min(max(((t * col) >> 4) + d, 0) >> 3, 31) << (5 * c)
        return out

    def outputs(self):
        return self.hblank, self.vblank, self.dot

    def gpustat(self):
        mode = self.mode
        interlace = (mode >> 5) & 1
        if self.vblank:
            odd = 0
        elif interlace and (mode >> 2) & 1:
            odd = self.field
        else:
            odd = (self.disp_y ^ self.line ^ self.v1) & 1
        busy = self.state in self.BUSY
        reading = int(self.state in self.READING)
        ready_dma = int(not busy and self.count != 16)
        dreq = (0, int(self.count != 16), ready_dma, reading)[self.dma_dir]
        idle = int(self.count == 0 and self.state == self.IDLE)
        return ((self.draw_mode & 0x7FF) | (self.mask << 11) | ((self.field if interlace else 1) << 13)
                | (((mode >> 7) & 1) << 14) | (((self.draw_mode >> 11) & 1) << 15)
                | (((mode >> 6) & 1) << 16) | ((mode & 3) << 17) | (((mode >> 2) & 1) << 19)
                | (((mode >> 3) & 1) << 20) | (((mode >> 4) & 1) << 21) | (interlace << 22)
                | (self.display_off << 23) | (self.irq << 24) | (dreq << 25) | (idle << 26)
                | (reading << 27) | (ready_dma << 28) | (self.dma_dir << 29) | (odd << 31))

    def read(self, phys):
        return self.gpustat() if phys & 4 else self.gpuread

    def step(self, edge, rises, access=None):
        """Apply edge: the video timing (from the registers before it), then a write."""
        pal = (self.mode >> 3) & 1
        interlace = (self.mode >> 5) & 1
        total = self.frac + self.NUM[pal]
        ticks = 2 if total >= 2 * self.DEN else 1
        self.frac = total - ticks * self.DEN
        tick = self.tick + ticks
        old_vblank, old_irq = self.vblank, self.irq
        if tick >= self.LINE[pal]:
            tick -= self.LINE[pal]
            if self.line + 1 >= self.FRAME[pal] - (interlace & self.field):
                self.line = 0
                self.field ^= interlace
            else:
                self.line += 1
            if self.line == self.v1:
                self.vblank = 0
            if self.line == self.v2:
                self.vblank = 1
        self.tick = tick
        self.hblank = int(tick < 488 or tick >= self.HBLANK_START[pal])
        divider = 7 if (self.mode >> 6) & 1 else self.DIVIDERS[self.mode & 3]
        phase = self.dot_phase + ticks
        self.dot = int(phase >= divider)
        self.dot_phase = phase - divider if self.dot else phase
        gp0 = gp1 = gpuread = False
        data = 0
        if access:
            phys, write = access
            if write is not None:
                data = write[0]
                gp1, gp0 = bool(phys & 4), not phys & 4
            elif not phys & 4:
                if self.state in (self.READ_A, self.READ_B, self.READ_C):
                    raise CpuError("GPUREAD committed while a VRAM word was being fetched")
                gpuread = True
        self.execute(gp0, gpuread, data)
        if gp1:
            self.write(access[0], data)
        if self.vblank and not old_vblank:
            rises.append((edge, 0))
        if self.irq and not old_irq:
            rises.append((edge, 1))

    def execute(self, gp0, gpuread, data):
        """One edge of the GP0 FIFO and the executor (ps1_gpu.sv's order)."""
        st, have = self.state, self.count != 0
        head = self.fifo[self.rptr]
        px, py = (self.x0 + self.cx) & 0x3FF, (self.y0 + self.cy) & 0x1FF
        mask_bit = 0x8000 if self.mask & 1 else 0
        pop = we = re = False
        wdat, raddr = 0, py * 1024 + px
        if st in (self.IDLE, self.PARAM):
            pop = have
        elif st == self.FILL:
            we, wdat = True, self.color
        elif st == self.WRITE_LO:
            pop = we = have
            wdat = (head & 0xFFFF) | mask_bit
        elif st == self.WRITE_HI:
            we, wdat = True, self.hi | mask_bit
        elif st in (self.READ_A, self.READ_B):
            re = True
        elif st == self.COPY_R:
            re = True
            raddr = ((self.sy0 + self.cy) & 0x1FF) * 1024 + ((self.sx0 + self.cx) & 0x3FF)
        elif st == self.COPY_W:
            we, wdat = True, self.vram_rdat | mask_bit
        elif st in (self.LNEXT, self.LNEXTV):
            pop = have
        elif st == self.RECT_R:
            re = self.reads_dest()
        elif st == self.RECT_W:                  # E6h bit 1: leave masked pixels alone
            dest = self.vram_rdat
            we = not (self.mask & 2 and dest & 0x8000)
            if self.is_line:                     # lines dither with E1h bit 9, flat or not
                d = self.DITHER[py & 3][px & 3] if self.draw_mode & 0x200 else 0
                color = 0
                for c in range(3):
                    color |= min(max(((self.lrgb >> (8 * c)) & 0xFF) + d, 0) >> 3, 31) << (5 * c)
            elif self.poly and self.shaded:
                color = self.shade_color(px, self.row)
            else:
                color = self.color
            if self.semi:
                wdat = blend(dest, color, (self.draw_mode >> 5) & 3) | mask_bit
            else:
                wdat = color | mask_bit
        elif st == self.CLUT:
            if self.cl_idx < self.clut_size():
                re = True
                raddr = ((self.clut >> 6) & 0x1FF) * 1024 + (((self.clut & 0x3F) * 16 + self.cl_idx) & 0x3FF)
        elif st == self.TEX_A:
            re, raddr = True, self.texel_addr()
        elif st == self.TEX_B:
            re = self.reads_dest()
        elif st == self.TEX_W:
            texel = self.texw if self.tmode() >= 2 else self.clut_rdat
            dest = self.vram_rdat
            we = texel != 0 and not (self.mask & 2 and dest & 0x8000)
            color = self.tex_color(texel, px, py)
            if self.semi and texel & 0x8000:
                wdat = 0x8000 | blend(dest, color, (self.draw_mode >> 5) & 3) | mask_bit
            else:
                wdat = color | mask_bit
        rdat = self.vram_rdat                    # read data from the previous edge
        if st == self.CLUT and self.cl_idx:
            self.clut_mem[(self.cl_idx - 1) & 0xFF] = rdat
        if st == self.TEX_B:                     # the CLUT entry for the fetched word
            if self.tex_hold:                    # ... or the one the last pixel used
                rdat = self.texw
            u, _ = self.texel_uv()
            index = (rdat >> ((u & 3) * 4)) & 0xF if self.tmode() == 0 else (rdat >> ((u & 1) * 8)) & 0xFF
            self.clut_rdat = self.clut_mem[index]
        if we:
            self.vram[py * 1024 + px] = wdat
        if re:
            self.vram_rdat = self.vram[raddr]
        push = gp0 and self.count != 16
        if push:
            self.fifo[self.wptr] = data
            self.wptr = (self.wptr + 1) & 15
        if pop:
            self.rptr = (self.rptr + 1) & 15
        self.count += int(push) - int(pop)
        last = self.left == 1
        if st == self.IDLE and have:
            self.cmd, self.pidx = head >> 24, 0
            cmd = self.cmd
            if cmd == 0x02:
                self.color = (((head >> 3) & 0x1F) | (((head >> 11) & 0x1F) << 5)
                              | (((head >> 19) & 0x1F) << 10))
                self.state = self.PARAM
            elif cmd in (0x80, 0xA0, 0xC0):
                self.state = self.PARAM
            elif 0x20 <= cmd <= 0x3F:            # triangle or quad
                self.color = (((head >> 3) & 0x1F) | (((head >> 11) & 0x1F) << 5)
                              | (((head >> 19) & 0x1F) << 10))
                self.c0, self.shaded = head & 0xFFFFFF, (head >> 28) & 1
                self.tex, self.raw = (head >> 26) & 1, (head >> 24) & 1
                self.semi, self.state = (head >> 25) & 1, self.PARAM
            elif 0x40 <= cmd <= 0x5F:            # line or polyline
                self.color = (((head >> 3) & 0x1F) | (((head >> 11) & 0x1F) << 5)
                              | (((head >> 19) & 0x1F) << 10))
                self.c0, self.shaded = head & 0xFFFFFF, (head >> 28) & 1
                self.semi, self.polyline = (head >> 25) & 1, (cmd >> 3) & 1
                self.state = self.PARAM
            elif 0x60 <= cmd <= 0x7F and not cmd & 0x04:      # flat rectangle
                self.color = (((head >> 3) & 0x1F) | (((head >> 11) & 0x1F) << 5)
                              | (((head >> 19) & 0x1F) << 10))
                self.semi, self.state = (head >> 25) & 1, self.PARAM
            elif 0x60 <= cmd <= 0x7F:            # textured rectangle
                self.c0, self.semi, self.raw = head & 0xFFFFFF, (head >> 25) & 1, (head >> 24) & 1
                self.state = self.PARAM
            elif cmd == 0x01:                    # clear the texture (CLUT) cache
                self.clut_valid = 0
            elif cmd == 0x1F:
                self.irq = 1
            elif cmd == 0xE1:
                self.draw_mode = head & 0x3FFF
            elif cmd == 0xE2:
                self.tex_window = head & 0xFFFFF
            elif cmd == 0xE3:
                self.area_tl = head & 0xFFFFF
            elif cmd == 0xE4:
                self.area_br = head & 0xFFFFF
            elif cmd == 0xE5:
                self.offset = head & 0x3FFFFF
            elif cmd == 0xE6:
                self.mask = head & 3
        elif st == self.PARAM and have:
            self.params[self.pidx] = head
            rect = self.cmd >> 5 == 3
            if self.cmd >> 5 == 1:
                stride = 1 + ((self.cmd >> 4) & 1) + ((self.cmd >> 2) & 1)
                last = (4 if self.cmd & 0x08 else 3) * stride - ((self.cmd >> 4) & 1) - 1
                if self.cmd & 0x04:              # CLUT from UV0, page (bits 0-8, 11) from UV1
                    if self.pidx == 1:
                        self.clut = head >> 16
                    if self.pidx == stride + 1:
                        self.draw_mode = (self.draw_mode & ~0x9FF) | ((head >> 16) & 0x9FF)
            elif self.cmd >> 5 == 2:
                last = 2 if self.cmd & 0x10 else 1
            else:
                if rect:
                    last = (0 if (self.cmd >> 3) & 3 else 1) + ((self.cmd >> 2) & 1)
                else:
                    last = 2 if self.cmd == 0x80 else 1
            if self.pidx == last:
                self.state = self.SETUP
            self.pidx = (self.pidx + 1) & 15
        elif st == self.SETUP:
            p0, p1, p2 = self.params[:3]
            self.cx = self.cy = self.poly = self.is_line = 0
            if self.cmd >> 5 == 2:                   # line: the first segment
                self.la, self.lca = p0, self.c0
                self.lb, self.lcb = (p2, p1 & 0xFFFFFF) if self.shaded else (p1, self.c0)
                self.state = self.LSETUP
            elif self.cmd >> 5 == 1:                   # triangle or quad (CLUT first)
                self.tri, self.cl_idx = 0, 0
                self.state = self.CLUT if self.tex and self.clut_needs_load() else self.PREP
            elif self.cmd >> 5 == 3:               # flat rectangle, clipped to the area
                x = sext(sext(p0 & 0x7FF, 11) + sext(self.offset & 0x7FF, 11), 11)
                y = sext(sext((p0 >> 16) & 0x7FF, 11) + sext((self.offset >> 11) & 0x7FF, 11), 11)
                textured = (self.cmd >> 2) & 1
                size = p2 if textured else p1
                rw, rh = {0: (size & 0x3FF, (size >> 16) & 0x1FF), 1: (1, 1), 2: (8, 8),
                          3: (16, 16)}[(self.cmd >> 3) & 3]
                cx0, cy0 = max(x, self.area_tl & 0x3FF), max(y, (self.area_tl >> 10) & 0x3FF)
                cx1 = min(x + rw - 1, self.area_br & 0x3FF)
                cy1 = min(y + rh - 1, (self.area_br >> 10) & 0x3FF)
                width, height = (cx1 - cx0 + 1) & 0x7FF, (cy1 - cy0 + 1) & 0x3FF
                self.x0, self.y0 = cx0 & 0x3FF, cy0 & 0x1FF
                draw = rw and rh and cx0 <= cx1 and cy0 <= cy1
                self.clut = (p1 >> 16) & 0xFFFF
                du, dv = (cx0 - x) & 0xFF, (cy0 - y) & 0xFF
                self.u0 = ((p1 & 0xFF) - du if self.draw_mode & 0x1000 else (p1 & 0xFF) + du) & 0xFF
                self.v0 = (((p1 >> 8) & 0xFF) - dv if self.draw_mode & 0x2000 else ((p1 >> 8) & 0xFF) + dv) & 0xFF
                self.cl_idx = 0
                if not draw:
                    self.state = self.IDLE
                elif not textured:
                    self.state = self.RECT_R
                else:
                    self.state = self.CLUT if self.clut_needs_load() else self.TEX_A
            elif self.cmd == 0x02:                 # x to 16 pixels, width rounded up to 16
                width, height = ((p1 & 0x3FF) + 15) & 0x7F0, (p1 >> 16) & 0x1FF
                self.x0, self.y0 = p0 & 0x3F0, (p0 >> 16) & 0x1FF
                self.state = self.FILL if width and height else self.IDLE
            else:
                size = p2 if self.cmd == 0x80 else p1
                width = (((size & 0xFFFF) - 1) & 0x3FF) + 1
                height = ((((size >> 16) & 0xFFFF) - 1) & 0x1FF) + 1
                if self.cmd == 0x80:
                    self.sx0, self.sy0 = p0 & 0x3FF, (p0 >> 16) & 0x1FF
                    self.x0, self.y0 = p1 & 0x3FF, (p1 >> 16) & 0x1FF
                    self.state = self.COPY_R
                else:
                    self.x0, self.y0 = p0 & 0x3FF, (p0 >> 16) & 0x1FF
                    self.state = self.WRITE_LO if self.cmd == 0xA0 else self.READ_A
            if self.cmd >> 5 not in (1, 2):      # polygons and lines set up their own
                self.width, self.left = width, width * height
        elif st in (self.FILL, self.WRITE_HI, self.COPY_W):
            self.state = self.IDLE if last else {self.FILL: self.FILL, self.WRITE_HI: self.WRITE_LO,
                                                  self.COPY_W: self.COPY_R}[st]
        elif st == self.WRITE_LO and have:
            self.hi = head >> 16
            self.state = self.IDLE if last else self.WRITE_HI
        elif st == self.COPY_R:
            self.state = self.COPY_W
        elif st == self.READ_A:
            self.state = self.READ_B
        elif st == self.READ_B:
            self.rd_lo, self.state = rdat, self.READ_C
        elif st == self.READ_C:
            self.gpuread, self.state = (rdat << 16) | self.rd_lo, self.READ_W
        elif st == self.READ_W and gpuread:
            self.state = self.IDLE if self.left == 0 else self.READ_A
        elif st == self.RECT_R:
            self.state = self.RECT_W
        elif st == self.RECT_W:
            self.state = ((self.LPIX if self.is_line else self.STEP if self.poly else self.IDLE)
                          if last else
                          self.RECT_R if self.reads_dest() or self.cx + 1 == self.width else self.RECT_W)
        elif st == self.CLUT:
            if self.cl_idx == self.clut_size():
                self.clut_valid, self.clut_cached = 1, self.clut
                self.clut_8bit = int(self.tmode() == 1)
                self.state = self.PREP if self.cmd >> 5 == 1 else self.TEX_A
            self.cl_idx += 1
        elif st == self.TEX_A:
            self.state, self.tex_hold = self.TEX_B, False
        elif st == self.TEX_B:
            self.texw, self.state = rdat, self.TEX_W
        elif st == self.TEX_W:
            self.tex_hold = self.next_texel_in_word() and not (we and py * 1024 + px == self.texel_addr())
            self.state = ((self.STEP if self.poly else self.IDLE) if last
                          else self.TEX_B if self.tex_hold else self.TEX_A)
        elif st == self.PREP:
            tri = self.triangle()
            if tri:
                self.verts, self.shade = tri
                self.row, self.state = self.verts[0][1], self.EDGE0
            elif self.cmd & 0x08 and not self.tri:
                self.tri = 1
            else:
                self.state = self.IDLE
        elif st in (self.EDGE0, self.EDGE1, self.EDGE2) and not self.edge_half:
            self.edge_half = 1          # the edge divider's first cycle
        elif st in (self.EDGE0, self.EDGE1):
            self.edge_half = 0
            self.state += 1
        elif st == self.EDGE2:
            self.edge_half = 0
            divisions = 2 * (3 * self.shaded + 2 * self.tex)
            self.state, self.grad_wait = (self.GRAD, 10 * divisions) if divisions else (self.ROW, 0)
        elif st == self.GRAD:
            self.grad_wait -= 1
            if self.grad_wait == 0:
                self.state = self.ROW
        elif st == self.ROW:
            span = self.span()
            if span:
                x0, width = span
                self.x0, self.y0, self.width, self.left = x0 & 0x3FF, self.row & 0x1FF, width, width
                self.cx = self.cy = 0
                self.poly, self.state = 1, (self.TEX_A if self.tex else self.RECT_R)
            else:
                self.state = self.STEP
        elif st == self.STEP:
            self.poly = 0
            self.row += 1
            if self.row >= self.verts[2][1]:
                if self.cmd & 0x08 and not self.tri:
                    self.tri, self.state = 1, self.PREP
                else:
                    self.state = self.IDLE
            else:
                self.state = self.ROW
        elif st == self.LSETUP:
            seg = self.line_setup()
            done = self.LNEXT if self.polyline else self.IDLE
            if seg is None:
                self.state = done
            else:
                k, self.lcur, self.lstep = seg
                self.lleft = k + 1
                if k == 0:
                    self.state = self.LPIX
                else:
                    self.state = self.LDIV
                    self.lwait = self.LINE_DIV_CYCLES * (5 if self.shaded else 2)
        elif st == self.LDIV:
            self.lwait -= 1
            if self.lwait == 0:
                self.state = self.LPIX
        elif st == self.LPIX:
            if self.lleft == 0:
                self.state = self.LNEXT if self.polyline else self.IDLE
            else:
                self.lleft -= 1
                cur = self.lcur
                x, y = (cur[0] >> 32) & 2047, (cur[1] >> 32) & 2047
                rgb = sum(((cur[2 + c] >> 12) & 0xFF) << (8 * c) for c in range(3))
                self.lcur = [a + b for a, b in zip(cur, self.lstep)]
                tl, br = self.area_tl, self.area_br
                if tl & 0x3FF <= x <= br & 0x3FF and (tl >> 10) & 0x3FF <= y <= (br >> 10) & 0x3FF:
                    self.x0, self.y0, self.width, self.left = x & 0x3FF, y & 0x1FF, 1, 1
                    self.cx = self.cy = 0
                    self.is_line, self.lrgb, self.state = 1, rgb, self.RECT_R
        elif st == self.LNEXT and have:
            if head & 0xF000F000 == 0x50005000:
                self.state = self.IDLE
            else:
                self.la, self.lca = self.lb, self.lcb
                if self.shaded:
                    self.lcb, self.state = head & 0xFFFFFF, self.LNEXTV
                else:
                    self.lb, self.state = head, self.LSETUP
        elif st == self.LNEXTV and have:
            self.lb, self.state = head, self.LSETUP
        if we or st in (self.READ_A, self.READ_B, self.RECT_W, self.TEX_W):    # raster order, VRAM wraps
            if self.cx + 1 == self.width:
                self.cx, self.cy = 0, (self.cy + 1) & 0x3FF
            else:
                self.cx = (self.cx + 1) & 0x7FF
            if self.left:
                self.left -= 1

    def reads_dest(self):
        """The pixel already in VRAM matters: blending, or E6h bit 1's mask check."""
        return bool(self.semi or self.mask & 2)

    def next_texel_in_word(self):
        """The row's next pixel takes its texel (before the E2h window, which moves whole
        groups of 8) from the VRAM word this one's is in: that word is not fetched again."""
        if self.tmode() >= 2:
            return False
        per_word = 4 if self.tmode() == 0 else 2
        if self.poly:
            x = (self.x0 + self.cx) & 0x3FF
            (u, v), (un, vn) = [(self.attr(3, n, self.row), self.attr(4, n, self.row)) for n in (x, x + 1)]
            return v == vn and u // per_word == un // per_word
        if self.cx + 1 == self.width:
            return False
        step = -1 if self.draw_mode & 0x1000 else 1
        u = (self.u0 + step * self.cx) & 0xFF
        return u // per_word == ((u + step) & 0xFF) // per_word

    def triangle(self):
        """The current triangle's vertices (offset added, sorted by y), or None if it is
        culled (1024 or more wide, 512 or more high) or has no area."""
        w = self.params + [0]
        stride = 1 + self.shaded + self.tex      # per corner: (colour) vertex (UV)
        words = []
        for k in range(4):
            col = w[stride * k - 1] if self.shaded and k else self.c0
            uv = w[stride * k + 1] & 0xFFFF if self.tex else 0
            words.append((w[stride * k], (col & 0xFFFFFF) | (uv << 24)))
        # A quad is (v0, v1, v2), then (v2, v1, v3) as DuckStation splits it
        p = [words[2], words[1], words[3]] if self.tri else words[:3]
        ox, oy = sext(self.offset & 0x7FF, 11), sext((self.offset >> 11) & 0x7FF, 11)
        v = [[sext(pos & 0x7FF, 11) + ox, sext((pos >> 16) & 0x7FF, 11) + oy, col]
             for pos, col in p]
        xs = [vx for vx, _, _ in v]
        ys = [vy for _, vy, _ in v]
        if max(xs) - min(xs) >= 1024 or max(ys) - min(ys) >= 512:
            return None
        # The shading origin: chosen by x before the sort, then followed through it
        if v[1][0] <= v[0][0]:
            origin = 2 if v[2][0] <= v[1][0] else 1
        elif v[2][0] < v[0][0]:
            origin = 2
        else:
            origin = 0
        for a, b in ((1, 2), (0, 1), (1, 2)):    # DuckStation's three conditional swaps
            if v[b][1] < v[a][1]:
                v[a], v[b] = v[b], v[a]
                origin = {a: b, b: a}.get(origin, origin)
        (x0, y0, c0), (x1, y1, c1), (x2, y2, c2) = v
        det = (x1 - x0) * (y2 - y1) - (x2 - x1) * (y1 - y0)
        if y0 == y2 or det == 0:
            return None
        grads = []
        for axis in (0, 1):                      # R G B U V, by x then by y
            for shift in (0, 8, 16, 24, 32):
                a0, a1, a2 = (c0 >> shift) & 0xFF, (c1 >> shift) & 0xFF, (c2 >> shift) & 0xFF
                if axis == 0:
                    n = (a1 - a0) * (y2 - y1) - (a2 - a1) * (y1 - y0)
                else:
                    n = (x1 - x0) * (a2 - a1) - (x2 - x1) * (a1 - a0)
                q = abs(n * 4096) // abs(det) * (1 if (n < 0) == (det < 0) else -1)
                grads.append((q << 12) & M32)
        xt, yt, ct = v[origin]
        return [(x, y) for x, y, _ in v], (ct, xt, yt, grads)

    def attr(self, c, x, y):
        """Attribute c (R G B U V) at a polygon pixel: the top byte of C_tl * 2^24 + 2^23
        + dC/dx (x - x_tl) + dC/dy (y - y_tl), mod 2^32."""
        ct, xt, yt, g = self.shade
        acc = (((ct >> (8 * c)) & 0xFF) << 24) + (1 << 23) + g[c] * (x - xt) + g[c + 5] * (y - yt)
        return (acc & M32) >> 24

    def line_setup(self):
        """The segment la-lb as DuckStation's DrawLine sets it up: None if culled, else
        k and the start [x, y, r, g, b] (32 and 12 fraction bits) and the steps."""
        ox, oy = sext(self.offset & 0x7FF, 11), sext((self.offset >> 11) & 0x7FF, 11)
        p = [(sext(w & 0x7FF, 11) + ox, sext((w >> 16) & 0x7FF, 11) + oy, c)
             for w, c in ((self.la, self.lca), (self.lb, self.lcb))]
        dx, dy = abs(p[1][0] - p[0][0]), abs(p[1][1] - p[0][1])
        if dx >= 1024 or dy >= 512:
            return None
        k = max(dx, dy)
        if p[0][0] >= p[1][0] and k > 0:
            p = p[::-1]
        (x0, y0, c0), (x1, y1, c1) = p

        def cdiv(a, b):                          # C division, truncating toward zero
            q = abs(a) // b
            return -q if a < 0 else q

        def div_xy(d):
            return cdiv((d << 32) + (k - 1 if d > 0 else -(k - 1) if d < 0 else 0), k)

        chans = [((c0 >> (8 * c)) & 0xFF, (c1 >> (8 * c)) & 0xFF) for c in range(3)]
        step = [0] * 5
        if k:
            step[0], step[1] = div_xy(x1 - x0), div_xy(y1 - y0)
            if self.shaded:
                step[2:] = [cdiv((b - a) << 12, k) for a, b in chans]
        cur = [(x0 << 32) + (1 << 31) - 1024, (y0 << 32) + (1 << 31) - (1024 if step[1] < 0 else 0)]
        cur += [(a << 12) + (1 << 11) for a, _ in chans]
        return k, cur, step

    def shade_color(self, x, y):
        """A Gouraud pixel's 15-bit colour, from the origin's colour and the gradients."""
        d = self.DITHER[y & 3][x & 3] if self.draw_mode & 0x200 else 0
        out = 0
        for c in range(3):
            out |= min(max(self.attr(c, x, y) + d, 0) >> 3, 31) << (5 * c)
        return out

    def span(self):
        """This row's pixels (first x, count), clipped to the drawing area, or None. A
        pixel is covered when ceil(left crossing) <= x < ceil(right crossing), the
        crossings taken exactly at the row."""
        (x0, y0), (x1, y1), (x2, y2) = self.verts
        y = self.row

        def crossing_ceil(xa, ya, xb, yb):       # ceil(xa + (y - ya)(xb - xa)/(yb - ya))
            num, den = xa * (yb - ya) + (y - ya) * (xb - xa), yb - ya
            return -((-num) // den)

        long_edge = crossing_ceil(x0, y0, x2, y2)
        short = crossing_ceil(x0, y0, x1, y1) if y < y1 else crossing_ceil(x1, y1, x2, y2)
        v1_right = (x1 > x0) if y1 == y0 else (x1 - x0) * (y2 - y0) > (x2 - x0) * (y1 - y0)
        left, right = (long_edge, short) if v1_right else (short, long_edge)
        first = max(left, self.area_tl & 0x3FF)
        last = min(right - 1, self.area_br & 0x3FF)
        if first > last or not (self.area_tl >> 10) & 0x3FF <= y <= (self.area_br >> 10) & 0x3FF:
            return None
        return first, last - first + 1

    def write(self, phys, data):
        """A GP1 command."""
        cmd = data >> 24
        if cmd == 0x00:
            self.reset_registers()
        elif cmd == 0x01:
            self.flush()
        elif cmd == 0x02:
            self.irq = 0
        elif cmd == 0x03:
            self.display_off = data & 1
        elif cmd == 0x04:
            self.dma_dir = data & 3
        elif cmd == 0x05:
            self.disp_x, self.disp_y = data & 0x3FF, (data >> 10) & 0x3FF
        elif cmd == 0x06:
            self.h1, self.h2 = data & 0xFFF, (data >> 12) & 0xFFF
        elif cmd == 0x07:
            self.v1, self.v2 = data & 0x3FF, (data >> 10) & 0x3FF
        elif cmd == 0x08:
            self.mode = data & 0xFF
            self.dot_phase = 0
        elif cmd == 0x09:
            self.vram_2mb = data & 1
        elif 0x10 <= cmd <= 0x1F:
            info = {2: self.tex_window, 3: self.area_tl, 4: self.area_br, 5: self.offset,
                    7: 2, 8: 0}
            if data & 0xF in info:
                self.gpuread = info[data & 0xF]



#--------------------------------------------------------------------------------------
# DMA controller
#--------------------------------------------------------------------------------------
class Dma:
    """ps1_dma (see its header): the registers, and each transfer's words.

    When a transfer happens depends on the devices' and the memory's timing, which the
    benches' memory models make random, so the RTL trace gives it: a B record when a
    segment (a SyncMode 0 transfer or chopping window, a SyncMode 1 block, a list node)
    begins, a D record for each word or halfword a device takes or gives (with its data)
    and a C record when a channel's transfer ends. The model works out the transfer
    itself (which RAM words, in what order, what goes to or comes from the device, the
    registers after each segment and at the end), applies each step at its record's
    edge and checks the RTL moved the same data, began a segment only where one ends,
    and did not pass over a channel the model knows was ready. The CPU runs between
    segments, so programs read the registers (timed accesses, which bring the model up
    to their cycle) to see that a transfer is over before they read its RAM."""

    BASE = 0x1F801080
    TOP = 0x1F8010FC
    CHCR_MASK = 0x71770703

    def __init__(self, bus, memory):
        self.bus = bus
        self.mem = memory
        self.madr = [0] * 7
        self.bcr = [0] * 7
        self.chcr = [0] * 6 + [2]
        self.dpcr = 0x07654321
        self.dicr = 0                    # bits 0-6, 15, 16-23 and the flags 24-30
        self.records = collections.deque()
        self.gens = {}                   # channel: its transfer, under way
        self.reqs = {}                   # channel: the step that transfer waits for
        self.edge = 0                    # the edge being applied
        self.rises = None

    # Registers -----------------------------------------------------------------------
    def master(self):
        flags = (self.dicr >> 24) & 0x7F
        return int(bool(self.dicr & 0x8000) or (bool(self.dicr & 0x800000) and bool(flags)))

    def read(self, phys):
        index = (phys - self.BASE) >> 2
        ch, reg = index >> 2, index & 3
        if ch < 7:
            return (self.madr[ch], self.bcr[ch], self.chcr[ch], 0)[reg]
        return (self.dpcr, self.dicr | (self.master() << 31), 0x7FFAC68B, 0x00FFFFF7)[reg]

    def write(self, phys, data, byte_enable):
        index = (phys - self.BASE) >> 2
        ch, reg = index >> 2, index & 3
        mask = sum(0xFF << (8 * lane) for lane in range(4) if byte_enable & (1 << lane))
        def merge(old):
            return (old & ~mask) | (data & mask)
        if ch < 7:
            if reg == 0:
                self.madr[ch] = merge(self.madr[ch]) & 0xFFFFFF
            elif reg == 1:
                self.bcr[ch] = merge(self.bcr[ch])
            elif reg == 2:
                if ch == 6:
                    self.chcr[6] = (merge(self.chcr[6]) & 0x51000000) | 2
                else:
                    self.chcr[ch] = merge(self.chcr[ch]) & self.CHCR_MASK
        elif reg == 0:
            self.dpcr = merge(self.dpcr)
        elif reg == 1:
            keep = (mask & 0x00FF807F) | 0      # stored bits in the written lanes
            value = (self.dicr & ~keep) | (data & keep)
            if byte_enable & 8:
                value &= ~(data & 0x7F000000)
            self.dicr = value & 0x7FFF807F

    def runnable(self, ch):
        return bool(self.chcr[ch] & 0x01000000) and bool(self.dpcr & (8 << (4 * ch)))

    def surely_ready(self, ch):
        """Ready whatever its device does: forced by bit 28, or ending at once."""
        if not self.runnable(ch) or ch in self.gens:
            return False
        mode = (self.chcr[ch] >> 9) & 3
        return bool(self.chcr[ch] & 0x10000000) or mode == 3 or (
            mode == 2 and bool(self.madr[ch] & 0x800000))

    def check_pick(self, ch, edge):
        """ch begins a segment: no channel the model knows was ready may come first."""
        best = None
        for n in range(7):
            if n == ch or self.surely_ready(n):
                prio = (self.dpcr >> (4 * n)) & 7
                if best is None or prio <= best[1]:
                    best = (n, prio)
        if best[0] != ch:
            raise CpuError(f"DMA channel {ch} runs at edge {edge}, where the model would run "
                           f"{best[0]}")

    def flag(self, ch):
        old = self.master()
        if self.dicr & (0x10000 << ch) and self.dicr & 0x800000:
            self.dicr |= 0x1000000 << ch
        if self.master() and not old:
            self.rises.append((self.edge, 3))

    # Transfers -----------------------------------------------------------------------
    def transfer(self, ch):
        """The transfer as ps1_dma runs it; yields each device transfer it waits for and
        is sent what a device read gave."""
        cc = self.chcr[ch]
        mode = (cc >> 9) & 3
        to_dev = bool(cc & 1) or mode == 2
        step = -4 if (cc & 2) and mode != 2 else 4
        addr = self.madr[ch] & 0xFFFFFC

        def word(addr, last):
            if to_dev:
                value = self.mem.read_word(addr & 0x1FFFFC)
                if ch == 2:
                    yield ("gpu_w", value)
                elif ch == 4:
                    yield ("spu_w", value & 0xFFFF)
                    yield ("spu_w", value >> 16)
                return
            if ch == 6:
                value = 0x00FFFFFF if last else (addr - 4) & 0x1FFFFF
            elif ch == 2:
                value = yield ("gpu_r",)
            elif ch == 4:
                low = yield ("spu_r",)
                value = low | ((yield ("spu_r",)) << 16)
            elif ch == 3:
                value = yield ("cd_r",)
            else:
                value = 0
            self.mem.write_word(addr & 0x1FFFFC, value, 0xF)

        def slice_end():                 # the slice interrupt mode: a flag per segment
            if self.dicr & (1 << ch):
                self.flag(ch)

        if mode == 3:
            return
        if mode == 2:
            if self.madr[ch] & 0x800000:
                return
            while True:
                yield ("seg",)
                self.chcr[ch] &= ~0x10000000
                header = self.mem.read_word(addr & 0x1FFFFC)
                addr = (addr + 4) & 0xFFFFFF
                for _ in range(header >> 24):
                    yield from word(addr, False)
                    addr = (addr + 4) & 0xFFFFFF
                nxt = header & 0xFFFFFF
                self.madr[ch] = nxt
                addr = nxt & 0xFFFFFC
                slice_end()
                if nxt & 0x800000:
                    return
        size = (self.bcr[ch] & 0xFFFF) or 0x10000
        if mode == 0:
            chop = bool(cc & 0x100)
            window = 1 << ((cc >> 16) & 7)
            yield ("seg",)
            self.chcr[ch] &= ~0x10000000
            for i in range(size):
                if chop and i and i % window == 0:   # the CPU's chopping window
                    self.madr[ch] = addr
                    self.bcr[ch] = (self.bcr[ch] & ~0xFFFF) | ((size - i) & 0xFFFF)
                    yield ("seg",)
                yield from word(addr, i == size - 1)
                addr = (addr + step) & 0xFFFFFF
            if chop:
                self.madr[ch] = addr
                self.bcr[ch] &= ~0xFFFF
            return
        blocks = (self.bcr[ch] >> 16) or 0x10000
        for left in range(blocks - 1, -1, -1):
            yield ("seg",)
            self.chcr[ch] &= ~0x10000000
            for i in range(size):
                yield from word(addr, i == size - 1)
                addr = (addr + step) & 0xFFFFFF
            self.madr[ch] = addr
            self.bcr[ch] = (self.bcr[ch] & 0xFFFF) | ((left & 0xFFFF) << 16)
            if left:
                slice_end()

    def resume(self, ch, value=None, first=False):
        gen = self.gens[ch]
        try:
            self.reqs[ch] = next(gen) if first else gen.send(value)
        except StopIteration:
            self.reqs[ch] = None

    def event(self, edge, rises):
        """The RTL's DMA record at this edge, if any: returns the device access to apply
        ((kind, ...), value, channel) after checking it."""
        if not self.records or self.records[0][0] > edge:
            return None
        cycle, kind, ch, data = self.records.popleft()
        if cycle < edge:
            raise CpuError(f"DMA record at edge {cycle} was passed over")
        self.edge, self.rises = edge, rises
        if kind in ("B", "C"):
            for other, req in self.reqs.items():
                if other != ch and req != ("seg",):
                    raise CpuError(f"DMA channel {ch} acts at edge {edge} while channel "
                                   f"{other} is inside a segment (it waits for {req})")
        if ch not in self.gens:
            if kind == "D":
                raise CpuError(f"DMA channel {ch} moves {data:08x} at edge {edge} before "
                               "its transfer began")
            self.check_pick(ch, edge)
            self.gens[ch] = self.transfer(ch)
            self.resume(ch, first=True)
        elif kind == "B":
            self.check_pick(ch, edge)
        req = self.reqs[ch]
        if kind == "B":
            if req != ("seg",):
                raise CpuError(f"DMA channel {ch} begins a segment at edge {edge}, where the "
                               f"model expects {req}")
            self.resume(ch)
            return None
        if kind == "C":
            if req is not None:
                raise CpuError(f"DMA channel {ch} ends at edge {edge}, but the model still "
                               f"expects {req}")
            self.chcr[ch] &= ~0x01000000
            self.flag(ch)
            del self.gens[ch], self.reqs[ch]
            return None
        if req is None or req == ("seg",):
            raise CpuError(f"DMA channel {ch} moves {data:08x} at edge {edge}, where the "
                           f"model expects {req}")
        return req, data, ch


class Bus:
    """The devices that need the system clock: the root counters, the GPU and the SPU.

    The counters sample the GPU's timing outputs as they stood after the previous
    edge, unless the bench's GPU-timing port (bit 3) has taken them over; its value
    reaches the counters two edges after the store's cycle. rises collects (edge,
    I_STAT bit) for every interrupt line that rose."""

    def __init__(self, memory=None):
        self.timers = Timers()
        self.gpu = Gpu()
        self.spu = Spu()
        self.dma = Dma(self, memory)
        self.edge = 0                    # the last edge applied
        self.port = 0                    # the bench's GPU-timing port, as the counters see it
        self.changes = []                # (first edge that sees it, port value)
        self.rises = []

    def set_lines(self, value, first_edge):
        self.changes.append((first_edge, value & 0xF))

    def advance(self, cycle):
        for edge in range(self.edge + 1, cycle):
            self.step(edge)

    def step(self, edge, timer_access=None, gpu_access=None, spu_access=None):
        dma = self.dma.event(edge, self.rises)
        if dma is not None:
            (kind, *want), data, ch = dma
            if gpu_access or spu_access or timer_access:
                raise CpuError(f"a DMA transfer and a CPU access at the same edge {edge}")
            got = None
            if kind == "gpu_w":
                if self.gpu.count == 16:
                    raise CpuError(f"DMA writes GP0 at edge {edge} with the FIFO full")
                got = want[0]
                gpu_access = (GPU_GP0, (want[0], 0xF))
            elif kind == "gpu_r":
                got = self.gpu.gpuread
                gpu_access = (GPU_GP0, None)
            elif kind == "spu_w":
                got = want[0]
                spu_access = ("dma", want[0])
            elif kind == "spu_r":
                if not self.spu.ff or self.spu.ff_wr:
                    raise CpuError(f"DMA reads the SPU's FIFO at edge {edge} while it has no "
                                   "read data")
                got = self.spu.ff[0]
                spu_access = ("dma_r", None)
            else:                                        # the CD-ROM has no data yet
                got = 0
            if got != data:
                raise CpuError(f"DMA {kind} at edge {edge}: the RTL moved {data:08x}, the "
                               f"model {got:08x}")
            self.dma.resume(ch, got if kind in ("gpu_r", "spu_r", "cd_r") else None)
        while self.changes and self.changes[0][0] <= edge:
            self.port = self.changes.pop(0)[1]
        if self.port & 8:
            levels = (self.port & 1, (self.port >> 1) & 1, (self.port >> 2) & 1)
        else:
            levels = self.gpu.outputs()
        self.timers.step(edge, levels, self.rises, timer_access)
        self.gpu.step(edge, self.rises, gpu_access)
        self.spu.step(edge, spu_access, self.rises)
        self.edge = edge

    def access(self, cycle, phys, write=None):
        """A timer, DMA, GPU or SPU access committed at cycle; returns what a read
        returns."""
        self.advance(cycle)
        if Dma.BASE <= phys <= Dma.TOP:
            value = self.dma.read(phys)
            if write is not None:
                old = self.dma.master()
                self.dma.write(phys, write[0], write[1])
                if self.dma.master() and not old:
                    self.rises.append((cycle, 3))
            self.step(cycle)
        elif SPU_BASE <= phys <= SPU_TOP:
            value = self.spu.read(phys)
            self.step(cycle, spu_access=(phys, write))
        elif TIMER_BASE <= phys <= TIMER_TOP:
            value = self.timers.read(phys)
            self.step(cycle, timer_access=(phys, write))
        else:
            value = self.gpu.read(phys)
            self.step(cycle, gpu_access=(phys, write))
        return value


#--------------------------------------------------------------------------------------
# CD-ROM and SPU registers (until Gates 6 and 8 give them commands and sound)
#--------------------------------------------------------------------------------------
class JoyPorts:
    """ps1_io's registers while no byte is being sent."""

    def __init__(self):
        self.reset()

    def reset(self):
        self.mode, self.ctrl, self.baud, self.held = 0, 0, 0, False

    def read(self, offset):
        if offset == 0x0:
            return 0
        if offset == 0x4:
            if self.baud:
                raise CpuError("reading JOY_STAT with JOY_BAUD set (the timer) is not modeled")
            return 0 if self.held else 0x5
        if offset == 0x8:
            return self.ctrl << 16 | self.mode
        if offset == 0xC:
            return self.baud << 16
        return 0                                          # SIO1

    def write(self, offset, data, byte_enable):
        mask = sum(0xFF << 8 * lane for lane in range(4) if byte_enable & 1 << lane)
        if offset == 0x0 and byte_enable & 1:
            self.held = True
        elif offset == 0x8:
            word = (self.ctrl << 16 | self.mode) & ~mask | data & mask
            if data & mask & 0x00400000:
                self.reset()
                return
            self.mode, self.ctrl = word & 0x013F, word >> 16 & 0x3F2F
            if self.ctrl & 0x1C00:
                raise CpuError("JOY_CTRL's interrupt enables are not modeled")
        elif offset == 0xC:
            self.baud = ((self.baud << 16) & ~mask | data & mask) >> 16 & 0xFFFF
        if self.held and self.ctrl & 1:
            raise CpuError("sending a byte on the controller port is not modeled")


class CdromRegs:
    """The CD-ROM registers that need no command (psx-spx CD-ROM I/O ports)."""

    def __init__(self):
        self.index = 0
        self.params = 0                  # bytes in the parameter FIFO
        self.enable = 0                  # interrupt enable, bits 0-4
        self.flags = 0                   # interrupt flags: nothing sets them yet

    def read(self, lane):
        """The register at the load's first byte, in every lane (no address increment)."""
        status = self.index | (0x08 if self.params == 0 else 0) | (0x10 if self.params < 16 else 0)
        interrupt = 0xE0 | (self.flags if self.index & 1 else self.enable)
        return (status, 0, 0, interrupt)[lane] * 0x01010101      # response and data FIFOs read 0

    def write(self, data, byte_enable):
        index = self.index                       # every lane uses the index from before
        if byte_enable & 2 and index == 0:
            raise CpuError("CD-ROM commands are not modeled (hvl/ps1_cdrom_tb.sv covers them)")
        if byte_enable & 1:
            self.index = data & 3
        if byte_enable & 4 and index == 0 and self.params < 16:
            self.params += 1
        if byte_enable & 4 and index == 1:
            self.enable = (data >> 16) & 0x1F
        if byte_enable & 8 and index == 1:
            self.flags &= ~(data >> 24) & 0x1F
            if data & 0x40000000:
                self.params = 0


def s16v(value):
    """Low 16 bits as a signed integer."""
    value &= 0xFFFF
    return value - 0x10000 if value & 0x8000 else value


def clamp16(value):
    return -0x8000 if value < -0x8000 else 0x7FFF if value > 0x7FFF else value


def load_gauss():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "hdl",
                        "ps1_spu_gauss.hex")
    table = []
    with open(path, encoding="ascii") as handle:
        for line in handle:
            line = line.strip()
            if line and not line.startswith("//"):
                table.append(s16v(int(line, 16)))
    assert len(table) == 512
    return table


def env_params(rate, mask, dec, exp, inv):
    """An envelope's counter increment and step (DuckStation's VolumeEnvelope::Reset)."""
    inc = 0x8000
    base = 7 - (rate & 3)
    step = ~base if ((dec ^ inv) | (dec & exp)) else base
    if rate < 44:
        step <<= 11 - (rate >> 2)
    elif rate >= 48:
        inc >>= (rate >> 2) - 11
        if (rate & mask) != mask:
            inc = max(inc, 1)
    return inc, step


def env_tick(counter, level, rate, dec, exp, inv, inc, step):
    """One envelope tick: (counter, level, still active)."""
    if exp:
        if dec:
            step = (step * level) >> 15
        elif level >= 0x6000:
            if rate < 40:
                step >>= 2
            elif rate >= 44:
                inc >>= 2
            else:
                step >>= 1
                inc >>= 1
    counter += inc
    if not counter & 0x8000:
        return counter, level, True
    new = level + step
    if not dec:
        level = clamp16(new)
        return 0, level, level != (-0x8000 if step < 0 else 0x7FFF)
    if inv and (not exp or level < 0):
        level = min(max(new, -0x8000), 0)
        return 0, level, level < 0 and step != 0
    level = s16v(max(new, 0))
    return 0, level, level > 0


class Sweep:
    """A voice or main volume: fixed, or swept by an envelope. A register write sets it
    up from the written value; each tick takes its envelope from the register."""

    def __init__(self):
        self.level = self.counter = 0
        self.active = False

    @staticmethod
    def params(r):
        return r & 0x7F, (r >> 13) & 1, (r >> 14) & 1, (r >> 12) & 1

    def set(self, value):
        self.counter = 0
        if value & 0x8000:
            rate, dec, exp, inv = self.params(value)
            self.active = env_params(rate, 0x7F, dec, exp, inv)[0] > 0
        else:
            self.level, self.active = s16v(value << 1), False

    def tick(self, reg):
        if self.active:
            rate, dec, exp, inv = self.params(reg)
            inc, step = env_params(rate, 0x7F, dec, exp, inv)
            self.counter, self.level, self.active = env_tick(
                self.counter, self.level, rate, dec, exp, inv, inc, step)


class Voice:
    OFF, ATTACK, DECAY, SUSTAIN, RELEASE = range(5)

    def __init__(self):
        self.addr = self.counter = self.adsr_vol = self.adsr_counter = 0
        self.phase = self.OFF
        self.ignore = self.delay = self.has = 0
        self.shift = self.filt = self.flags = self.done = 0
        self.win = [0, 0, 0, 0]                  # last four decoded samples, oldest first
        self.repeat = 0
        self.vol = [Sweep(), Sweep()]


class Spu:
    """ps1_spu (see its header): registers, sound RAM, 24 ADPCM voices, reverb and the
    sound RAM interrupt.

    A frame (one stereo sample) is computed at every edge e with e % 768 == 0 (edges
    count from 1, so that is the edge ending the RTL's period cycle 767), after that
    edge's register access; the RTL holds off register accesses while it computes
    one, so the frame is atomic as far as the CPU can see. A sound RAM access in a frame
    that hits the interrupt address raises the flag at the next frame's edge; a transfer
    that hits it raises the flag at its own edge.

    The transfer FIFO (32 halfwords between DMA4 and sound RAM): DMA writes go in and
    DMA reads take its head at their D records; its moves to and from sound RAM (one
    every 16 clocks, and not while the RTL computes a frame) happen at the RTL's F
    records, which ff_moves holds, before that edge's other accesses."""

    PERIOD = 768
    POS = (0, 60, 115, 98, 122)
    NEG = (0, 0, -52, -55, -60)
    # psx-spx's 39-tap reverb resampling filter
    FIR = (-0x0001, 0, 0x0002, 0, -0x000A, 0, 0x0023, 0, -0x0067, 0, 0x010A, 0, -0x0268, 0,
           0x0534, 0, -0x0B90, 0, 0x2806, 0x4000, 0x2806, 0, -0x0B90, 0, 0x0534, 0, -0x0268,
           0, 0x010A, 0, -0x0067, 0, 0x0023, 0, -0x000A, 0, 0x0002, 0, -0x0001)

    def __init__(self):
        self.gauss = load_gauss()
        self.regs = [0] * 512
        self.ram = [0] * 0x40000
        self.voices = [Voice() for _ in range(24)]
        self.main = [Sweep(), Sweep()]
        self.kon = self.koff = self.endx = 0
        self.taddr = self.cap = 0
        self.noise, self.noise_timer = 1, 0
        self.samples = []
        self.rin = [[0] * 64, [0] * 64]          # reverb inputs, every frame, per side
        self.rpos = 0                            # their position (6 bits)
        self.rside = 0                           # the side reverb computes this frame
        self.ry = [[0] * 32, [0] * 32]           # reverb outputs at 22.05 kHz, per side
        self.rk = [0, 0]                         # the latest of each
        self.rba = 0                             # the reverb buffer address, halfwords
        self.irq_flag = self.irq_pend = 0
        self.rises = None
        self.edge = 0
        self.ff = collections.deque()            # the transfer FIFO
        self.ff_wr = 0                           # it holds write data
        self.ff_moves = collections.deque()      # the RTL's F records (edges)

    # Register access -----------------------------------------------------------------
    def half(self, h):
        if h < 0xC0:
            v, r = self.voices[h >> 3], h & 7
            if r == 6:
                return v.adsr_vol & 0xFFFF
            if r == 7:
                return v.repeat
            return self.regs[h]
        if h in (0xC4, 0xC5):
            return (self.kon >> (16 * (h & 1))) & 0xFFFF
        if h in (0xC6, 0xC7):
            return (self.koff >> (16 * (h & 1))) & 0xFFFF
        if h in (0xCE, 0xCF):
            return (self.endx >> (16 * (h & 1))) & 0xFFFF
        if h == 0xD4:                            # 1DA8h: no CPU reads of sound RAM
            return 0xFFFF
        if h == 0xD7:
            cnt = self.regs[0xD5]
            mode = (cnt >> 4) & 3
            n = len(self.ff)
            busy = (self.ff_wr and n) or (mode == 3 and n != 32)
            return ((cnt & 0x3F) | (self.irq_flag << 6) | (((cnt >> 5) & 1) << 7)
                    | (int(mode == 2 and n == 0) << 8)
                    | (int(mode == 3 and not self.ff_wr and n == 32) << 9)
                    | (int(bool(busy)) << 10) | (int(self.cap >= 0x200) << 11))
        if h in (0xDC, 0xDD):
            return self.main[h & 1].level & 0xFFFF
        if 0x100 <= h < 0x130:
            return self.voices[(h - 0x100) >> 1].vol[h & 1].level & 0xFFFF
        return self.regs[h]

    def read(self, phys):
        h = (phys - SPU_BASE) >> 1
        return self.half(h) | (self.half(h + 1) << 16)

    def write(self, phys, data, byte_enable):
        h = (phys - SPU_BASE) >> 1
        for k in range(2):
            lanes = (byte_enable >> (2 * k)) & 3
            if not lanes:
                continue
            keep = (0 if lanes & 1 else 0x00FF) | (0 if lanes & 2 else 0xFF00)
            word = (data >> (16 * k)) & 0xFFFF & ~keep
            self.write_half(h + k, (self.regs[h + k] & keep) | word, word)

    def write_half(self, h, merged, value):
        """Store merged (the halfword with the unwritten byte kept); act on value (the
        written bytes, the other byte 0)."""
        old = self.regs[h]
        self.regs[h] = merged
        if h < 0xC0:
            v, r = self.voices[h >> 3], h & 7
            if r < 2:
                v.vol[r].set(value)
            elif r in (4, 5) and v.phase != Voice.OFF:
                v.adsr_counter = 0
            elif r == 6:
                v.adsr_vol = s16v(value)
            elif r == 7:
                v.repeat, v.ignore = value, 1
        elif h in (0xC0, 0xC1):
            self.main[h & 1].set(value)
        elif h in (0xC4, 0xC5):
            shift = 16 * (h & 1)
            self.kon = (self.kon & ~(0xFFFF << shift)) | (value << shift)
        elif h in (0xC6, 0xC7):
            shift = 16 * (h & 1)
            self.koff = (self.koff & ~(0xFFFF << shift)) | (value << shift)
        elif h == 0xD1:
            self.rba = (value << 2) & 0x3FFFF
        elif h == 0xD3:
            self.taddr = (value << 3) & 0x7FFFF
        elif h == 0xD4:
            self.transfer_touch()
            self.ram[self.taddr >> 1] = value
            self.taddr = (self.taddr + 2) & 0x7FFFF
        elif h == 0xD5:
            if (merged >> 4) & 3 != 3 and not self.ff_wr:   # leaving mode 3: no read data
                self.ff.clear()
            if old & 0x8000 and not merged & 0x8000:
                for v in self.voices:
                    self.force_off(v)
            if not merged & 0x40:                        # acknowledge
                self.irq_flag = self.irq_pend = 0
        elif h in (0xDC, 0xDD):
            self.main[h & 1].level = s16v(value)

    # The sound RAM interrupt ------------------------------------------------------------
    def irq_enabled(self):
        return self.regs[0xD5] & 0x8040 == 0x8040

    def touch(self, addr):
        """A sound RAM access in a frame (halfword address)."""
        if self.irq_enabled() and (addr & 0x3FFFF) >> 2 == self.regs[0xD2]:
            self.irq_pend = 1

    def raise_irq(self):
        if not self.irq_flag:
            self.irq_flag = 1
            if self.rises is not None:
                self.rises.append((self.edge, 9))

    def transfer_touch(self):
        """A transfer (1DA8h or DMA) at the transfer address, at this edge."""
        if self.irq_enabled() and self.taddr >> 3 == self.regs[0xD2]:
            self.raise_irq()

    def ff_move(self):
        """The FIFO moves a halfword: its write data's head to sound RAM, or a fill."""
        if len(self.ff) > 32:
            raise CpuError(f"the SPU's FIFO holds {len(self.ff)} halfwords at edge {self.edge}")
        self.transfer_touch()
        if self.ff_wr and self.ff:
            self.ram[self.taddr >> 1] = self.ff.popleft()
        else:
            if len(self.ff) == 32:
                raise CpuError(f"the SPU's FIFO fills at edge {self.edge} while full")
            self.ff.append(self.ram[self.taddr >> 1])
            self.ff_wr = 0
        self.taddr = (self.taddr + 2) & 0x7FFFF

    def step(self, edge, access=None, rises=None):
        """Apply edge: the FIFO's move, a register access, then a frame if one is due."""
        self.edge, self.rises = edge, rises
        while self.ff_moves and self.ff_moves[0] < edge:
            raise CpuError(f"SPU FIFO record at edge {self.ff_moves[0]} was passed over")
        if self.ff_moves and self.ff_moves[0] == edge:
            self.ff_moves.popleft()
            self.ff_move()
        if access:
            phys, write = access
            if phys == "dma":                            # a DMA halfword into the FIFO
                if len(self.ff) == 32 or (self.ff and not self.ff_wr):
                    raise CpuError(f"DMA writes the SPU's FIFO at edge {edge} without room")
                self.ff.append(write)
                self.ff_wr = 1
            elif phys == "dma_r":                        # a DMA read takes its head
                self.ff.popleft()
            elif write is not None:
                self.write(phys, write[0], write[1])
        if edge % self.PERIOD == 0 and edge:
            if self.irq_pend and self.regs[0xD5] & 0x40:
                self.raise_irq()
            self.irq_pend = 0
            self.frame()

    # Voices ---------------------------------------------------------------------------
    def force_off(self, v):
        v.delay = 0
        if v.phase != Voice.OFF:
            v.adsr_vol, v.phase = 0, Voice.OFF

    def adsr_params(self, i, v):
        """rate, mask, decreasing, exponential, target for the voice's phase."""
        lo, hi = self.regs[8 * i + 4], self.regs[8 * i + 5]
        if v.phase == Voice.ATTACK:
            return (lo >> 8) & 0x7F, 0x7F, 0, (lo >> 15) & 1, 0x7FFF
        if v.phase == Voice.DECAY:
            return ((lo >> 4) & 0xF) << 2, 0x7C, 1, 1, min(((lo & 0xF) + 1) * 0x800, 0x7FFF)
        if v.phase == Voice.SUSTAIN:
            return (hi >> 6) & 0x7F, 0x7F, (hi >> 14) & 1, (hi >> 15) & 1, 0
        return (hi & 0x1F) << 2, 0x7C, 1, (hi >> 5) & 1, 0         # release (and off)

    def tick_adsr(self, i, v):
        rate, mask, dec, exp, target = self.adsr_params(i, v)
        inc, step = env_params(rate, mask, dec, exp, 0)
        if inc > 0:
            v.adsr_counter, v.adsr_vol, _ = env_tick(v.adsr_counter, v.adsr_vol, rate, dec,
                                                     exp, 0, inc, step)
        if v.phase != Voice.SUSTAIN:
            if v.phase == Voice.DECAY:
                reached = v.adsr_vol < target
            else:
                reached = v.adsr_vol <= target if dec else v.adsr_vol >= target
            if reached:
                v.phase = {Voice.ATTACK: Voice.DECAY, Voice.DECAY: Voice.SUSTAIN,
                           Voice.RELEASE: Voice.OFF}[v.phase]
                v.adsr_counter = 0

    def key_on(self, i, v):
        v.addr = self.regs[8 * i + 3] & ~1
        v.counter = 3 << 12
        v.adsr_vol = v.adsr_counter = 0
        v.win = [0, 0, 0, 0]
        v.has, v.ignore, v.delay = 0, 0, 4
        v.phase = Voice.ATTACK

    def key_off(self, v):
        if v.phase not in (Voice.OFF, Voice.RELEASE):
            v.phase, v.adsr_counter = Voice.RELEASE, 0

    def decode(self, v):
        """Decode the voice's next sample of its block into the window."""
        j = v.done
        self.touch(v.addr * 4 + 1 + (j >> 2))
        word = self.ram[(v.addr * 4 + 1 + (j >> 2)) & 0x3FFFF]
        shift = 9 if v.shift > 12 else v.shift
        d = s16v(((word >> (4 * (j & 3))) & 0xF) << 12) >> shift
        f = v.filt
        pos, neg = (self.POS[f], self.NEG[f]) if f < 5 else (0, 0)
        x = clamp16(d + ((v.win[3] * pos) >> 6) + ((v.win[2] * neg) >> 6))
        v.win = v.win[1:] + [x]
        v.done += 1

    def interpolate(self, v):
        i, g, w = (v.counter >> 4) & 0xFF, self.gauss, v.win
        return (((w[0] * g[0xFF - i]) >> 14) + ((w[1] * g[0x1FF - i]) >> 14)
                + ((w[2] * g[0x100 + i]) >> 14) + ((w[3] * g[i]) >> 14)) >> 1

    def voice(self, i, prev):
        """One voice's sample: (left, right, volume), or None for an off voice."""
        v = self.voices[i]
        if v.phase == Voice.OFF:
            return None
        if not v.has:
            self.touch(v.addr * 4)
            if v.delay:
                if v.delay == 4:
                    self.endx &= ~(1 << i)
                if v.delay >= 2:
                    v.ignore = 0
                    if (self.ram[(v.addr * 4) & 0x3FFFF] >> 8) & 4:
                        v.repeat = v.addr
                v.delay -= 1
                return 0, 0, 0
            word = self.ram[(v.addr * 4) & 0x3FFFF]
            v.shift, v.filt, v.flags = word & 0xF, (word >> 4) & 0xF, (word >> 8) & 7
            v.has, v.done = 1, 0
            if v.flags & 4 and not v.ignore:
                v.repeat = v.addr
        while v.done <= (v.counter >> 12):
            self.decode(v)
        noise = (self.regs[0xCA] | (self.regs[0xCB] << 16)) >> i & 1
        if v.adsr_vol:
            sample = s16v(self.noise) if noise else self.interpolate(v)
            volume = (sample * v.adsr_vol) >> 15
        else:
            volume = 0
        self.tick_adsr(i, v)
        step = self.regs[8 * i + 2]
        if i and (self.regs[0xC8] | (self.regs[0xC9] << 16)) >> i & 1:
            step = ((s16v(step) * (clamp16(prev) + 0x8000)) >> 15) & 0xFFFF
        v.counter += min(step, 0x3FFF)
        if (v.counter >> 12) >= 28:
            v.counter -= 28 << 12
            v.has = 0
            v.addr = (v.addr + 2) & 0xFFFF
            if v.flags & 1:
                self.endx |= 1 << i
                v.addr = v.repeat & ~1
                if not v.flags & 2 and not noise:
                    self.force_off(v)
        left = (volume * v.vol[0].level) >> 15
        right = (volume * v.vol[1].level) >> 15
        v.vol[0].tick(self.regs[8 * i])
        v.vol[1].tick(self.regs[8 * i + 1])
        return left, right, volume

    # Reverb ---------------------------------------------------------------------------
    def raddr(self, off, minus1=False):
        """A reverb buffer address: off halfwords from the buffer address, wrapped into
        the buffer (ESA x 4 to 3FFFFh) by one subtraction, then one halfword back."""
        base = (self.regs[0xD1] << 2) & 0x3FFFF
        a = self.rba + (off & 0x3FFFF)
        if a >= 0x40000:
            a = a - 0x40000 + base
        a &= 0x3FFFF
        if minus1:
            a = (a - 1 + (0x40000 - base)) & 0x3FFFF if a <= base else a - 1
        return a

    def reverb(self, in_l, in_r):
        """One frame of reverb: the side due runs at 22.05 kHz; returns both sides'
        44.1 kHz outputs (before the output volumes)."""
        fir, s, o = self.FIR, self.rside, 1 - self.rside
        self.rin[0][self.rpos], self.rin[1][self.rpos] = in_l, in_r
        x = self.rin[s]
        down = clamp16(sum(fir[i] * x[(self.rpos - 38 + i) & 63] for i in range(39)) >> 15)
        reg = lambda k: self.regs[0xE0 + k]
        vol = lambda k: s16v(self.regs[0xE0 + k])
        mul = lambda a, b: (a * b) >> 15
        master = bool(self.regs[0xD5] & 0x80)

        def rd(a):
            self.touch(a)
            return s16v(self.ram[a])

        def wr(a, value):
            self.touch(a)
            if master:
                self.ram[a] = clamp16(value) & 0xFFFF

        lin = mul(down, vol(30 + s))
        q0 = rd(self.raddr(reg(16 + s) * 4))                     # dSAME
        q1 = rd(self.raddr(reg(10 + s) * 4, True))               # mSAME - 2
        q2 = rd(self.raddr(reg(24 + o) * 4))                     # the other side's dDIFF
        wr(self.raddr(reg(10 + s) * 4), mul(lin + mul(q0, vol(7)) - q1, vol(2)) + q1)
        q3 = rd(self.raddr(reg(18 + s) * 4, True))               # mDIFF - 2
        q4 = rd(self.raddr(reg(12 + s) * 4))                     # mCOMB1
        wr(self.raddr(reg(18 + s) * 4), mul(lin + mul(q2, vol(7)) - q3, vol(2)) + q3)
        q5 = rd(self.raddr(reg(14 + s) * 4))                     # mCOMB2
        q6 = rd(self.raddr(reg(20 + s) * 4))                     # mCOMB3
        q7 = rd(self.raddr(reg(22 + s) * 4))                     # mCOMB4
        q8 = rd(self.raddr(((reg(26 + s) - reg(0)) & 0xFFFF) * 4))    # mAPF1 - dAPF1
        q9 = rd(self.raddr(((reg(28 + s) - reg(1)) & 0xFFFF) * 4))    # mAPF2 - dAPF2
        comb = mul(vol(3), q4) + mul(vol(4), q5) + mul(vol(5), q6) + mul(vol(6), q7)
        t1 = clamp16(comb - mul(vol(8), q8))
        wr(self.raddr(reg(26 + s) * 4), t1)
        t2 = clamp16(mul(t1, vol(8)) + q8 - mul(vol(9), q9))
        wr(self.raddr(reg(28 + s) * 4), t2)
        y = clamp16(mul(t2, vol(9)) + q9)

        self.rk[s] = (self.rk[s] + 1) & 31
        self.ry[s][self.rk[s]] = y
        out = [0, 0]
        out[s] = clamp16(sum(fir[2 * j] * self.ry[s][(self.rk[s] - j) & 31]
                             for j in range(20)) >> 14)
        out[o] = self.ry[o][(self.rk[o] - 9) & 31]
        if s == 1:
            base = (self.regs[0xD1] << 2) & 0x3FFFF
            self.rba = max((self.rba + 1) & 0x3FFFF, base)
        self.rside = o
        self.rpos = (self.rpos + 1) & 63
        return out

    def frame(self, cd=(0, 0)):
        left = right = prev = cap1 = cap3 = 0
        rev_l = rev_r = 0
        eon = self.regs[0xCC] | ((self.regs[0xCD] & 0xFF) << 16)
        for i in range(24):
            result = self.voice(i, prev)
            if result is None:
                prev = 0
                continue
            left += result[0]
            right += result[1]
            if eon >> i & 1:
                rev_l += result[0]
                rev_r += result[1]
            prev = result[2]
            if i == 1:
                cap1 = prev
            elif i == 3:
                cap3 = prev
        cnt = self.regs[0xD5]
        if not cnt & 0x4000:
            left = right = rev_l = rev_r = 0
        # Noise (psx-spx): a 16-bit LFSR clocked at 20000h >> shift samples per step
        self.noise_timer -= ((cnt >> 8) & 3) + 4
        parity = ((self.noise >> 15) ^ (self.noise >> 12) ^ (self.noise >> 11)
                  ^ (self.noise >> 10) ^ 1) & 1
        if self.noise_timer < 0:
            self.noise = ((self.noise << 1) | parity) & 0xFFFF
            self.noise_timer += 0x20000 >> ((cnt >> 10) & 0xF)
            if self.noise_timer < 0:
                self.noise_timer += 0x20000 >> ((cnt >> 10) & 0xF)
        if cnt & 1:
            cd_l = (cd[0] * s16v(self.regs[0xD8])) >> 15
            cd_r = (cd[1] * s16v(self.regs[0xD9])) >> 15
            left += cd_l
            right += cd_r
            if cnt & 4:
                rev_l += cd_l
                rev_r += cd_r
        out = self.reverb(clamp16(rev_l), clamp16(rev_r))
        left += (out[0] * s16v(self.regs[0xC2])) >> 15
        right += (out[1] * s16v(self.regs[0xC3])) >> 15
        out_l = ((clamp16(left) * self.main[0].level) >> 15) & 0xFFFF
        out_r = ((clamp16(right) * self.main[1].level) >> 15) & 0xFFFF
        self.samples.append((out_l, out_r))
        self.main[0].tick(self.regs[0xC0])
        self.main[1].tick(self.regs[0xC1])
        for base, value in ((0x000, cd[0]), (0x400, cd[1]), (0x800, clamp16(cap1)),
                            (0xC00, clamp16(cap3))):
            if self.regs[0xD6] & 0xC:                    # RAM_CTRL bits 3-2
                self.touch((base | self.cap) >> 1)
            self.ram[(base | self.cap) >> 1] = value & 0xFFFF
        self.cap = (self.cap + 2) & 0x3FF
        if not self.cap & 2 and (self.kon or self.koff):
            kon, koff = self.kon, self.koff
            self.kon = self.koff = 0
            for i, v in enumerate(self.voices):
                if koff >> i & 1:
                    self.key_off(v)
                if kon >> i & 1:
                    self.key_on(i, v)


#--------------------------------------------------------------------------------------
# CPU
#--------------------------------------------------------------------------------------
class Cpu:
    def __init__(self, memory, reset_pc=RESET_PC, fpa=False, tlb=False):
        self.mem = memory
        self.fpa = R3010() if fpa else None   # R3010 FPA (mips32_1 FPU_ENABLE = 1); none on a PS1
        self.tlb = R3000Tlb() if tlb else None  # R3000 TLB (mips32_1 TLB_ENABLE = 1); none on a PS1
        self.randoms = None              # Random at each TLBWR/MFC0 from it (W records)
        self.r = [0] * 32
        self.hi = 0
        self.lo = 0
        self.pc = reset_pc
        self.npc = (reset_pc + 4) & M32
        # Load in its delay slot (applied after the current instruction) and the load the
        # current instruction issues.
        self.ld_reg = 0
        self.ld_val = 0
        self.next_ld_reg = 0
        self.next_ld_val = 0
        self.branch_in_slot = False
        self.events = []
        self.hazards = []
        self.done = False
        self.status = None
        self.steps = 0
        self.cur_pc = reset_pc
        self.scratchpad = bytearray(SCRATCHPAD_SIZE)
        self.cache_control = 0
        self.icache = {}                 # line -> [tag, valid bits, four words]
        self.gte = [0] * 64              # GTE data registers 0-31, control 32-63
        # COP0
        self.sr = 0x00400000             # BEV set from reset
        self.cause = 0
        self.epc = 0
        self.badvaddr = 0
        self.tar = 0
        self.bpc = self.bpcm = self.bda = self.bdam = self.dcic = 0
        self.slot_taken = False          # the branch before the delay slot was taken
        self.trace_pending = False       # the next instruction follows a taken branch's slot
        self.slot_target = 0             # ... and its target (TAR)
        self.irq_stat = 0                # interrupt controller
        self.irq_mask = 0
        self.irq_src = 0
        self.bus = Bus(memory)           # root counters, DMA, GPU and SPU
        self.cdrom = CdromRegs()
        self.load_lane = 0               # byte lane of the load in progress
        self.joy = JoyPorts()
        self.spu = self.bus.spu
        # Timing from the RTL trace: the cycle of each timed access (T records, None
        # when there is no RTL trace) and of each interrupt taken (Q records)
        self.stamps = None
        self.interrupt_cycles = {}
        # Interrupt replay
        self.replay_interrupts = False
        self.interrupt_points = set()
        self.irq_waiting = 0             # instructions the pending interrupt has waited
        self.irq_latency = []
        self.irq_missed = []

    # Register access ---------------------------------------------------------------
    def rd(self, reg):
        if reg and reg == self.ld_reg:
            self.hazards.append((self.cur_pc, reg))
        return self.r[reg]

    def wr(self, reg, value):
        if reg == 0:
            return
        value &= M32
        self.r[reg] = value
        if reg == self.ld_reg:
            self.ld_reg = 0
        self.events.append(("R", reg, value, self.cur_pc))

    def wr_load(self, reg, value):
        if reg == 0:
            return
        value &= M32
        if reg == self.ld_reg:
            self.ld_reg = 0
        self.next_ld_reg = reg
        self.next_ld_val = value
        self.events.append(("R", reg, value, self.cur_pc))

    def branch(self, target, taken=True):
        if self.branch_in_slot:
            raise CpuError(f"branch at {self.cur_pc:08x} is in a branch delay slot")
        self.slot_follows = True
        self.next_slot_taken = taken
        if taken:
            self.npc = target & M32
            self.next_slot_target = target & M32

    # Memory access -------------------------------------------------------------------
    def phys(self, vaddr):
        """The physical address of an access the checks have allowed."""
        return self.tlb.phys(vaddr) if self.tlb else Memory.translate(vaddr)

    def internal(self, vaddr):
        """'spad' or 'ctrl' for a CPU-internal data address, else None."""
        phys = self.phys(vaddr)
        if SCRATCHPAD <= phys < SCRATCHPAD + SCRATCHPAD_SIZE:
            if vaddr >> 29 == 5:
                raise CpuError(f"scratchpad through kseg1 ({vaddr:08x}) is a bus access "
                               "on the PS1; ps1_cpu serves it from the scratchpad")
            return "spad"
        if phys & ~3 == CACHE_CONTROL:
            return "ctrl"
        if vaddr >= 0xC0000000 and not self.tlb:
            raise CpuError(f"kseg2 address {vaddr:08x} is not modeled")
        return None

    def tlb_translate(self, vaddr, store):
        """With --tlb, look vaddr up (setting SR.TS on a double match): None, or the
        Trap its fault raises (a data breakpoint outranks it). Returns (trap, cacheable)."""
        if not self.tlb:
            return None, None
        try:
            return None, self.tlb.translate(vaddr, store)[1]
        except TlbFault as fault:
            return Trap(fault.code, badvaddr=vaddr, tlb=True, utlb=fault.utlb), None

    def user_mode(self):
        return bool(self.sr & 0x2)

    def check_data_address(self, addr, align, store):
        dtrap = self.data_breakpoint(addr, store)
        if addr & (align - 1) or (self.user_mode() and addr >= 0x80000000):
            raise Trap(EXC_ADES if store else EXC_ADEL, badvaddr=addr)
        fault, _ = self.tlb_translate(addr, store)
        if dtrap:
            raise Trap(EXC_BP, debug=True)
        if fault:
            raise fault

    # COP0 breakpoints (DCIC) -----------------------------------------------------------
    def dcic_enabled(self, addr, kind_bits):
        mask = (1 << 23) | kind_bits | (1 << (30 if addr < 0x80000000 else 29))
        return self.dcic & mask == mask

    def exec_breakpoint(self, pc):
        """Check the instruction at pc: set the status bits; True to trap."""
        if not self.dcic_enabled(pc, 1 << 24) or not self.bpcm or (pc ^ self.bpc) & self.bpcm:
            return False
        self.dcic |= 0x03                                    # DB, PC
        return bool(self.dcic & 0x80000000)

    def data_breakpoint(self, addr, store):
        """Check a load or store address: set the status bits; True to trap."""
        kind = (1 << 25) | (1 << (27 if store else 26))
        if not self.dcic_enabled(addr, kind) or not self.bdam or (addr ^ self.bda) & self.bdam:
            return False
        self.dcic |= 0x05 | (0x10 if store else 0x08)        # DB, DA, W or R
        return bool(self.dcic & 0x80000000)

    def trace_breakpoint(self, pc):
        """Check the instruction after a taken branch's delay slot: status; True to trap."""
        if not self.trace_pending or not self.dcic_enabled(pc, 1 << 28):
            return False
        self.dcic |= 0x21                                    # DB, T
        return bool(self.dcic & 0x80000000)

    def fetch_word(self, vaddr):
        if vaddr & 3 or (self.user_mode() and vaddr >= 0x80000000):
            raise Trap(EXC_ADEL, badvaddr=vaddr)
        fault, cacheable = self.tlb_translate(vaddr, False)
        if fault:
            raise fault
        if (vaddr >= 0xC0000000 and not self.tlb) or self.internal(vaddr):
            raise CpuError(f"instruction fetch from {vaddr:08x}")
        phys = self.phys(vaddr)
        if cacheable is None:
            cacheable = vaddr < 0xA0000000
        if not cacheable or not self.cache_control & 0x800:
            return self.mem.read_word(phys)
        index, word, tag = (phys >> 4) & 0xFF, (phys >> 2) & 3, phys >> 12
        line = self.icache.get(index)
        if line and line[0] == tag and line[1] & (1 << word):
            return line[2][word]
        if not line or line[0] != tag:
            line = self.icache[index] = [tag, 0, [0, 0, 0, 0]]
        line[1] |= 1 << word
        line[2][word] = self.mem.read_word(phys)
        return line[2][word]

    def irq_line(self):
        """Cause.IP2: the interrupt controller's output."""
        return int(bool(self.irq_stat & self.irq_mask))

    def ip_lines(self):
        """Cause.IP7-2: IP2 from the interrupt controller, IP5 from the R3010."""
        return (self.irq_line() << 10) | (int(self.fpa.line()) << 13 if self.fpa else 0)

    def next_stamp(self, phys):
        """The cycle the RTL committed this timed access in (None without a trace)."""
        if self.stamps is None:
            return None
        if not self.stamps:
            raise CpuError(f"the RTL trace has no T record for the access to {phys:08x}")
        return self.stamps.popleft()

    def sync(self, cycle):
        """Step the root counters and the GPU to cycle and latch the interrupts I_STAT
        has seen by then (a line that rises at edge e sets its I_STAT bit at e + 1)."""
        self.bus.advance(cycle)
        self.latch_irqs(lambda edge: edge + 1 <= cycle - 1)

    def latch_irqs(self, due):
        kept = []
        for edge, bit in self.bus.rises:
            if due(edge):
                self.irq_stat |= 1 << bit
            else:
                kept.append((edge, bit))
        self.bus.rises = kept

    def load_word(self, vaddr):
        if self.sr & 0x10000:
            raise CpuError(f"load from {vaddr:08x} with SR.IsC set is not modeled")
        phys = self.phys(vaddr) & ~3
        if phys in (I_STAT, I_MASK):
            cycle = self.next_stamp(phys)
            if cycle is not None:
                self.sync(cycle)
            return self.irq_stat if phys == I_STAT else self.irq_mask
        if Dma.BASE <= phys <= Dma.TOP:
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"reading {phys:08x} (DMA) needs the RTL's cycles")
            self.sync(cycle)
            return self.bus.access(cycle, phys)
        if TIMER_BASE <= phys <= TIMER_TOP:
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"reading {phys:08x} (root counters) needs the RTL's cycles")
            self.sync(cycle)
            return self.bus.access(cycle, phys)
        if phys in (GPU_GP0, GPU_GP1):
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"reading {phys:08x} (GPU) needs the RTL's cycles")
            self.sync(cycle)
            return self.bus.access(cycle, phys)
        if JOY_BASE <= phys <= JOY_TOP:
            return self.joy.read(phys - JOY_BASE)
        if phys == CDROM:
            return self.cdrom.read(self.load_lane)
        if SPU_BASE <= phys <= SPU_TOP:
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"reading {phys:08x} (SPU) needs the RTL's cycles")
            self.sync(cycle)
            return self.bus.access(cycle, phys)
        target = self.internal(vaddr)
        if target == "spad":
            offset = self.phys(vaddr) & (SCRATCHPAD_SIZE - 4)
            return int.from_bytes(self.scratchpad[offset:offset + 4], "little")
        if target == "ctrl":
            return self.cache_control
        return self.mem.read_word(self.phys(vaddr))

    def store(self, vaddr, data, byte_enable):
        phys = self.phys(vaddr) & ~3
        mask = 0
        for lane in range(4):
            if byte_enable & (1 << lane):
                mask |= 0xFF << (8 * lane)
        target = self.internal(vaddr)
        if target == "ctrl":
            self.cache_control = (self.cache_control & ~mask) | (data & mask)
            return
        if self.sr & 0x10000:                             # SR.IsC: to the cache only
            index, word = (phys >> 4) & 0xFF, (phys >> 2) & 3
            line = self.icache.setdefault(index, [None, 0, [0, 0, 0, 0]])
            if self.cache_control & 0x4:                  # tag test: invalidate the line
                line[0], line[1] = data >> 12, 0
            else:
                line[2][word] = (line[2][word] & ~mask) | (data & mask)
            return
        if target == "spad":
            offset = phys & (SCRATCHPAD_SIZE - 4)
            for lane in range(4):
                if byte_enable & (1 << lane):
                    self.scratchpad[offset + lane] = (data >> (8 * lane)) & 0xFF
            return
        self.events.append(("S", phys, byte_enable, data & mask, self.cur_pc))
        if phys == TB_CTRL:
            if byte_enable != 0xF:
                raise CpuError("the control port takes word stores only")
            self.done = True
            self.status = data & M32
            return
        if phys == TB_IRQ:
            if byte_enable != 0xF:
                raise CpuError("the interrupt port takes word stores only")
            source = data & 0x7FF
            self.irq_stat |= source & ~self.irq_src
            self.irq_src = source
            return
        if phys == TB_GPU:
            if byte_enable != 0xF:
                raise CpuError("the GPU-timing port takes word stores only")
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError("the GPU-timing port needs the RTL's cycles")
            # The bench's register takes the value at the next edge; the counters see it
            # one edge later
            self.bus.set_lines(data, cycle + 2)
            return
        if phys in (I_STAT, I_MASK):
            cycle = self.next_stamp(phys)
            if cycle is not None:
                self.sync(cycle)
            if phys == I_STAT:
                self.irq_stat &= (data | ~mask) & 0x7FF
            else:
                self.irq_mask = ((self.irq_mask & ~mask) | (data & mask)) & 0x7FF
            if cycle is not None:                     # rises latched at the same edge
                self.latch_irqs(lambda edge: edge + 1 == cycle)
            return
        if Dma.BASE <= phys <= Dma.TOP:
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"writing {phys:08x} (DMA) needs the RTL's cycles")
            self.sync(cycle)
            self.bus.access(cycle, phys, (data, byte_enable))
            return
        if TIMER_BASE <= phys <= TIMER_TOP:
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"writing {phys:08x} (root counters) needs the RTL's cycles")
            self.sync(cycle)
            self.bus.access(cycle, phys, (data, byte_enable))
            return
        if phys in (GPU_GP0, GPU_GP1):
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"writing {phys:08x} (GPU) needs the RTL's cycles")
            self.sync(cycle)
            self.bus.access(cycle, phys, (data, byte_enable))
            return
        if JOY_BASE <= phys <= JOY_TOP:
            self.joy.write(phys - JOY_BASE, data, byte_enable)
            return
        if phys == CDROM:
            self.cdrom.write(data, byte_enable)
            return
        if SPU_BASE <= phys <= SPU_TOP:
            cycle = self.next_stamp(phys)
            if cycle is None:
                raise CpuError(f"writing {phys:08x} (SPU) needs the RTL's cycles")
            self.sync(cycle)
            self.bus.access(cycle, phys, (data, byte_enable))
            return
        self.mem.write_word(phys, data, byte_enable)

    # Execution -----------------------------------------------------------------------
    def interrupt_pending(self):
        ip = (self.cause & 0x300) | self.ip_lines()
        return bool(self.sr & 1) and bool(ip & self.sr & 0xFF00)

    def enter_exception(self, code, epc_pc, in_slot, badvaddr=None, ce=0, debug=False,
                        tlb=False, utlb=False):
        """Exception entry: Cause, EPC, BadVAddr, the KU/IE stack, and the vector."""
        # A load in its delay slot completes; a load the faulting instruction issued
        # does not happen.
        if self.ld_reg:
            self.r[self.ld_reg] = self.ld_val
        self.ld_reg = 0
        self.next_ld_reg = 0
        self.r[0] = 0
        self.epc = (epc_pc - 4) & M32 if in_slot else epc_pc
        taken = in_slot and self.slot_taken
        self.cause = ((self.cause & 0x300) | (code << 2) | (ce << 28) | (int(taken) << 30)
                      | (int(in_slot) << 31))
        if taken:
            self.tar = self.slot_target
        if badvaddr is not None:
            self.badvaddr = badvaddr & M32
        if tlb:
            self.tlb.fault(self.badvaddr)
        self.sr = (self.sr & ~0x3F) | ((self.sr << 2) & 0x3F)
        self.pc = ((0xBFC00100 if self.sr & 0x00400000 else 0x80000000)
                   | (0x40 if debug else 0x00 if utlb else 0x80))
        self.npc = (self.pc + 4) & M32
        self.branch_in_slot = False
        self.trace_pending = False
        self.events.append(("X", code, int(in_slot), self.epc, self.badvaddr))

    def interrupted_command(self):
        """An interrupt taken at a GTE command: the command runs all the same."""
        try:
            instr = self.fetch_word(self.pc)
        except Trap:
            return
        if instr >> 25 == 0x25 and self.sr >> 30 & 1:
            self.gte_command(instr & 0x1FFFFFF, self.pc)

    def step(self):
        # Interrupts, replayed at the instruction counts where the RTL took them; the
        # root counters are first stepped to the cycle the RTL took the interrupt in
        cycle = self.interrupt_cycles.get(self.steps)
        if cycle is not None:
            self.sync(cycle)
        pending = self.interrupt_pending()
        if pending and not self.replay_interrupts:
            self.interrupted_command()
            self.enter_exception(EXC_INT, self.pc, self.branch_in_slot)
            return
        if self.steps in self.interrupt_points:
            self.interrupt_points.discard(self.steps)
            if not pending:
                raise CpuError(f"the RTL takes an interrupt before instruction #{self.steps} "
                               f"({self.pc:08x}), where none is pending and enabled")
            self.irq_latency.append(self.irq_waiting)
            self.irq_waiting = 0
            self.interrupted_command()
            self.enter_exception(EXC_INT, self.pc, self.branch_in_slot)
            return
        if pending:
            self.irq_waiting += 1
        elif self.irq_waiting:
            self.irq_missed.append((self.steps, self.pc, self.irq_waiting))
            self.irq_waiting = 0

        pc = self.pc
        self.cur_pc = pc
        in_slot = self.branch_in_slot
        self.slot_follows = False
        self.next_slot_taken = False
        try:
            try:
                instr = self.fetch_word(pc)
            except Trap:
                self.exec_breakpoint(pc)                     # status only: AdEL wins
                self.trace_breakpoint(pc)
                self.events.append(("I", pc, None))
                raise
            self.events.append(("I", pc, instr))
            if self.exec_breakpoint(pc) | self.trace_breakpoint(pc):
                raise Trap(EXC_BP, debug=True)
            self.pc = self.npc
            self.npc = (self.npc + 4) & M32
            self.execute(instr, pc)
        except Trap as trap:
            self.steps += 1
            self.enter_exception(trap.code, pc, in_slot, trap.badvaddr, trap.ce, trap.debug,
                                 trap.tlb, trap.utlb)
            return
        self.trace_pending = in_slot and self.slot_taken
        self.branch_in_slot = self.slot_follows
        self.slot_taken = self.next_slot_taken
        if self.next_slot_taken:
            self.slot_target = self.next_slot_target
        # The load issued by the previous instruction lands now; the one issued by this
        # instruction becomes the pending load.
        if self.ld_reg:
            self.r[self.ld_reg] = self.ld_val
        self.ld_reg, self.ld_val = self.next_ld_reg, self.next_ld_val
        self.next_ld_reg = 0
        self.r[0] = 0
        self.steps += 1

    def run(self, max_steps):
        while not self.done:
            if self.steps >= max_steps:
                raise CpuError(f"no end-of-test store within {max_steps} instructions")
            self.step()
        # A pending load may still be in its delay slot; let it land.
        if self.ld_reg:
            self.r[self.ld_reg] = self.ld_val
            self.ld_reg = 0

    def execute(self, ins, pc):
        op = ins >> 26
        rs = (ins >> 21) & 31
        rt = (ins >> 16) & 31
        rd = (ins >> 11) & 31
        sa = (ins >> 6) & 31
        fn = ins & 63
        imm = ins & 0xFFFF
        simm = s16(imm)

        if op == 0:
            if fn == 0x00:
                self.wr(rd, self.rd(rt) << sa)
            elif fn == 0x02:
                self.wr(rd, self.rd(rt) >> sa)
            elif fn == 0x03:
                self.wr(rd, s32(self.rd(rt)) >> sa)
            elif fn == 0x04:
                self.wr(rd, self.rd(rt) << (self.rd(rs) & 31))
            elif fn == 0x06:
                self.wr(rd, self.rd(rt) >> (self.rd(rs) & 31))
            elif fn == 0x07:
                self.wr(rd, s32(self.rd(rt)) >> (self.rd(rs) & 31))
            elif fn == 0x08:
                self.branch(self.rd(rs))
            elif fn == 0x09:
                target = self.rd(rs)
                self.wr(rd, pc + 8)
                self.branch(target)
            elif fn == 0x0C:
                raise Trap(EXC_SYS)
            elif fn == 0x0D:
                raise Trap(EXC_BP)
            elif fn == 0x10:
                self.wr(rd, self.hi)
            elif fn == 0x11:
                self.hi = self.rd(rs)
            elif fn == 0x12:
                self.wr(rd, self.lo)
            elif fn == 0x13:
                self.lo = self.rd(rs)
            elif fn == 0x18:
                product = s32(self.rd(rs)) * s32(self.rd(rt))
                self.lo = product & M32
                self.hi = (product >> 32) & M32
            elif fn == 0x19:
                product = self.rd(rs) * self.rd(rt)
                self.lo = product & M32
                self.hi = (product >> 32) & M32
            elif fn == 0x1A:
                self.divide_signed(self.rd(rs), self.rd(rt))
            elif fn == 0x1B:
                num, den = self.rd(rs), self.rd(rt)
                if den == 0:
                    self.lo = M32
                    self.hi = num
                else:
                    self.lo = num // den
                    self.hi = num % den
            elif fn in (0x20, 0x22):
                a, b = s32(self.rd(rs)), s32(self.rd(rt))
                result = a + b if fn == 0x20 else a - b
                if not -(1 << 31) <= result < (1 << 31):
                    raise Trap(EXC_OV)
                self.wr(rd, result)
            elif fn == 0x21:
                self.wr(rd, self.rd(rs) + self.rd(rt))
            elif fn == 0x23:
                self.wr(rd, self.rd(rs) - self.rd(rt))
            elif fn == 0x24:
                self.wr(rd, self.rd(rs) & self.rd(rt))
            elif fn == 0x25:
                self.wr(rd, self.rd(rs) | self.rd(rt))
            elif fn == 0x26:
                self.wr(rd, self.rd(rs) ^ self.rd(rt))
            elif fn == 0x27:
                self.wr(rd, ~(self.rd(rs) | self.rd(rt)))
            elif fn == 0x2A:
                self.wr(rd, int(s32(self.rd(rs)) < s32(self.rd(rt))))
            elif fn == 0x2B:
                self.wr(rd, int(self.rd(rs) < self.rd(rt)))
            else:
                raise Trap(EXC_RI)
        elif op == 1:
            # Every rt is a branch (none is reserved): rt bit 0 selects BGEZ or BLTZ, and $ra
            # is linked, taken or not, only when rt[4:1] = 1000 (DuckStation, cpu_core.cpp)
            value = s32(self.rd(rs))
            taken = value >= 0 if rt & 1 else value < 0
            if (rt & 0x1E) == 0x10:
                self.wr(31, pc + 8)
            self.branch(pc + 4 + (simm << 2), taken)
        elif op in (2, 3):
            if op == 3:
                self.wr(31, pc + 8)
            self.branch(((pc + 4) & 0xF0000000) | ((ins & 0x03FFFFFF) << 2))
        elif op in (4, 5):
            equal = self.rd(rs) == self.rd(rt)
            self.branch(pc + 4 + (simm << 2), equal if op == 4 else not equal)
        elif op in (6, 7):
            value = s32(self.rd(rs))
            self.branch(pc + 4 + (simm << 2), value <= 0 if op == 6 else value > 0)
        elif op == 8:
            result = s32(self.rd(rs)) + simm
            if not -(1 << 31) <= result < (1 << 31):
                raise Trap(EXC_OV)
            self.wr(rt, result)
        elif op == 9:
            self.wr(rt, self.rd(rs) + simm)
        elif op == 10:
            self.wr(rt, int(s32(self.rd(rs)) < simm))
        elif op == 11:
            self.wr(rt, int(self.rd(rs) < (simm & M32)))
        elif op == 12:
            self.wr(rt, self.rd(rs) & imm)
        elif op == 13:
            self.wr(rt, self.rd(rs) | imm)
        elif op == 14:
            self.wr(rt, self.rd(rs) ^ imm)
        elif op == 15:
            self.wr(rt, imm << 16)
        elif op == 16:
            self.execute_cop0(ins, rs, rt, rd)
        elif op == 18 and self.sr & 0x40000000:
            self.execute_cop2(ins, rs, rt, rd, pc)
        elif op == 17 and self.fpa and self.sr & 0x20000000:
            self.execute_cop1(ins, rs, rt, rd, simm, pc)
        elif op in (49, 57) and self.fpa:                 # LWC1, SWC1
            if not self.sr & 0x20000000:
                raise Trap(EXC_CPU, ce=1)
            addr = (self.rd(rs) + simm) & M32
            self.check_data_address(addr, 4, store=op == 57)
            if op == 49:
                self.fpa.fgr[rt] = self.load_word(addr)
            else:
                self.store(addr, self.fpa.fgr[rt], 0xF)
        elif op in (17, 18, 19):
            cop = op - 16
            if self.sr & (1 << (28 + cop)):
                raise CpuError(f"COP{cop} instruction {ins:08x} at {pc:08x} with CU{cop} set "
                               "is not modeled")
            raise Trap(EXC_CPU, ce=cop)
        elif op in (32, 33, 34, 35, 36, 37, 38):
            self.execute_load(op, rs, rt, simm, pc)
        elif op in (40, 41, 42, 43, 46):
            self.execute_store(op, rs, rt, simm, pc)
        elif op in (50, 58):                              # LWC2, SWC2
            if not self.sr & 0x40000000:
                raise Trap(EXC_CPU, ce=2)
            addr = (self.rd(rs) + simm) & M32
            self.check_data_address(addr, 4, store=op == 58)
            if op == 50:
                self.gte_write(rt, self.load_word(addr))
            else:
                self.store(addr, self.gte_read(rt), 0xF)
        elif op in (48, 49, 51, 56, 57, 59):
            raise CpuError(f"LWCn/SWCn {ins:08x} at {pc:08x} is not modeled")
        else:
            raise Trap(EXC_RI)

    def execute_cop1(self, ins, rs, rt, rd, simm, pc):
        """The R3010 (r3010_ref.py). An operation that raises the FPA's interrupt traps
        here, at the operation, when SR lets IP5 in (IEc and IM5); otherwise the
        interrupt waits like any other."""
        fpa = self.fpa
        if rs == 0:                                       # MFC1: delayed like a load
            self.wr_load(rt, fpa.fgr[rd])
            return
        if rs == 2:                                       # CFC1
            self.wr_load(rt, fpa.cfc(rd))
            return
        if rs == 4:                                       # MTC1
            fpa.fgr[rd] = self.rd(rt)
            return
        if rs == 6:                                       # CTC1: the line may rise; no trap here
            fpa.ctc(rd, self.rd(rt))
            return
        if rs == 8 and rt in (0, 1):                      # BC1F, BC1T
            self.branch((pc + 4 + (simm << 2)) & M32, fpa.condition() == bool(rt))
            return
        if rs == 8:
            fpa.unimplemented()
        else:
            fpa.cop1(ins)
        if fpa.line() and self.sr & 1 and self.sr & (1 << 13):
            raise Trap(EXC_INT)

    def execute_cop0(self, ins, rs, rt, rd):
        garbage = rs in (0, 4) and rd >= 16               # r16-r31: no CpU, no RI
        if self.user_mode() and not self.sr & 0x10000000 and not garbage:
            raise Trap(EXC_CPU, ce=0)
        if rs in (0, 4) and rd in (0, 1, 2, 4, 10) and not self.tlb:
            raise Trap(EXC_RI)
        debug_regs = {3: "bpc", 5: "bda", 9: "bdam", 11: "bpcm"}
        if rs == 0:                                       # MFC0: delayed like a load
            if garbage:
                value = 0
            elif rd == 1:
                value = self.next_random() << 8
            elif rd in (0, 2, 4, 10):
                value = self.tlb.mfc0(rd)
            elif rd in debug_regs:
                value = getattr(self, debug_regs[rd])
            elif rd == 6:
                value = self.tar
            elif rd == 7:
                value = self.dcic
            elif rd == 8:
                value = self.badvaddr
            elif rd == 12:
                value = self.sr | (0x00200000 if self.tlb and self.tlb.ts else 0)
            elif rd == 13:
                value = self.cause | self.ip_lines()
            elif rd == 14:
                value = self.epc
            elif rd == 15:
                value = PRID
            else:
                raise CpuError(f"MFC0 from COP0 register {rd} is not modeled")
            self.wr_load(rt, value)
        elif rs == 4:                                     # MTC0
            value = self.rd(rt)
            if rd == 12:
                mask = SR_WRITE_MASK & ~0x00200000 if self.tlb else SR_WRITE_MASK  # TS read-only
                self.sr = (self.sr & ~mask) | (value & mask)
            elif rd in (0, 2, 4, 10):
                self.tlb.mtc0(rd, value)
            elif rd == 13:
                self.cause = (self.cause & ~CAUSE_WRITE_MASK) | (value & CAUSE_WRITE_MASK)
            elif rd in debug_regs:
                setattr(self, debug_regs[rd], value)
            elif rd == 7:
                self.dcic = (self.dcic & ~DCIC_WRITE_MASK) | (value & DCIC_WRITE_MASK)
            elif rd in (1, 6, 8, 14, 15) or garbage:
                pass                                      # read-only
            else:
                raise CpuError(f"MTC0 to COP0 register {rd} is not modeled")
        elif rs & 0x10 and ins & 0x3F == 0x10:            # RFE
            self.sr = (self.sr & ~0xF) | ((self.sr >> 2) & 0xF)
        elif rs & 0x10 and self.tlb and ins & 0x3F in (1, 2, 6, 8):
            funct = ins & 0x3F
            if funct == 1:                                # TLBR
                self.tlb.tlbr()
            elif funct == 2:                              # TLBWI
                self.tlb.write(self.tlb.index)
            elif funct == 6:                              # TLBWR
                self.tlb.write(self.next_random())
            else:                                         # TLBP
                self.tlb.tlbp()
        else:
            raise CpuError(f"COP0 instruction {ins:08x} is not modeled")

    def next_random(self):
        """Random for a TLBWR or an MFC0 from it: the RTL's value (its W records), or
        without a trace 63 - (instructions % 56)."""
        if self.randoms is None:
            return 63 - self.steps % 56
        if not self.randoms:
            raise CpuError(f"the RTL trace has no W record for the Random read at "
                           f"{self.cur_pc:08x}")
        value = self.randoms.popleft()
        if not 8 <= value <= 63:
            raise CpuError(f"Random read as {value} at {self.cur_pc:08x}: outside 8-63")
        return value

    # GTE registers -------------------------------------------------------------------
    GTE_SIGNED16 = (1, 3, 5, 8, 9, 10, 11, 32 + 4, 32 + 12, 32 + 20, 32 + 26, 32 + 27,
                    32 + 29, 32 + 30)
    GTE_UNSIGNED16 = (7, 16, 17, 18, 19)

    def gte_write(self, index, value):
        value &= M32
        g = self.gte
        if index in self.GTE_SIGNED16:
            g[index] = (s16(value)) & M32
        elif index in self.GTE_UNSIGNED16:
            g[index] = value & 0xFFFF
        elif index == 15:                                 # SXYP: push the SXY FIFO
            g[12], g[13], g[14] = g[13], g[14], value
        elif index == 28:                                 # IRGB: set IR1-3
            g[28] = value & 0x7FFF
            for k in range(3):
                g[9 + k] = s16(((value >> (5 * k)) & 0x1F) * 0x80) & M32
        elif index == 30:                                 # LZCS: count leading sign bits
            g[30] = value
            sign = value >> 31
            count = 0
            while count < 32 and (value >> (31 - count)) & 1 == sign:
                count += 1
            g[31] = count
        elif index in (29, 31):                           # ORGB, LZCR: read-only
            pass
        elif index == 32 + 31:                            # FLAG
            flag = value & 0x7FFFF000
            g[index] = flag | (0x80000000 if flag & 0x7F87E000 else 0)
        else:
            g[index] = value

    def gte_read(self, index):
        g = self.gte
        if index == 15:
            return g[14]
        if index in (28, 29):                             # ORGB from IR1-3
            value = 0
            for k in range(3):
                ir = s32(g[9 + k])
                value |= min(max(int(ir / 0x80), 0), 0x1F) << (5 * k)
            return value
        return g[index]

    def execute_cop2(self, ins, rs, rt, rd, pc):
        if rs == 0:                                       # MFC2
            self.wr_load(rt, self.gte_read(rd))
        elif rs == 2:                                     # CFC2
            self.wr_load(rt, self.gte_read(32 + rd))
        elif rs == 4:                                     # MTC2
            self.gte_write(rd, self.rd(rt))
        elif rs == 6:                                     # CTC2
            self.gte_write(32 + rd, self.rd(rt))
        elif rs & 0x10:
            self.gte_command(ins & 0x1FFFFFF, pc)
        else:
            raise CpuError(f"COP2 form {ins:08x} at {pc:08x} is not modeled")

    # GTE commands ----------------------------------------------------------------------
    UNR = [max(0, (0x40000 // (i + 0x100) + 1) // 2 - 0x101) for i in range(257)]

    def gte_flag(self, bit):
        self.gte_flags |= 1 << bit

    def gte_mac_check(self, index, value):
        """Check a MAC1-3 accumulation against 44 bits and wrap it to 44 bits."""
        if value > 0x7FFFFFFFFFF:
            self.gte_flag(31 - index)
        elif value < -0x80000000000:
            self.gte_flag(28 - index)
        value &= (1 << 44) - 1
        return value - (1 << 44) if value >> 43 else value

    def gte_mac0_check(self, value):
        if value > 0x7FFFFFFF:
            self.gte_flag(16)
        elif value < -0x80000000:
            self.gte_flag(15)
        return value

    def gte_sat(self, value, low, high, bit):
        if value < low:
            self.gte_flag(bit)
            return low
        if value > high:
            self.gte_flag(bit)
            return high
        return value

    def gte_set_mac_ir(self, index, value, shift, lm):
        """MAC<index> = value >> shift (32 bits); IR<index> saturated (FLAG 24-22)."""
        mac = s32(value >> shift)
        self.gte[24 + index] = mac & M32
        self.gte[8 + index] = self.gte_sat(mac, 0 if lm else -0x8000, 0x7FFF, 25 - index) & M32

    def gte_matrix(self, mx):
        c, g = self.gte[32:], self.gte
        def pair(word):
            return s16(word), s16(word >> 16)
        def mat(base):
            a, b = pair(c[base]); cc, d = pair(c[base + 1]); e, f = pair(c[base + 2])
            h, i = pair(c[base + 3]); j = s16(c[base + 4])
            return [[a, b, cc], [d, e, f], [h, i, j]]
        if mx == 3:                                       # garbage matrix (psx-spx)
            r = g[6] & 0xFF
            rt = mat(0)
            return [[-r * 16, r * 16, s32(g[8])], [rt[0][2]] * 3, [rt[1][1]] * 3]
        return mat([0, 8, 16][mx])

    def gte_vector(self, vx):
        g = self.gte
        if vx == 3:
            return [s32(g[9]), s32(g[10]), s32(g[11])]
        return [s16(g[2 * vx]), s16(g[2 * vx] >> 16), s32(g[2 * vx + 1])]

    def gte_row(self, index, translation, row, vector):
        acc = translation << 12
        for m, v in zip(row, vector):
            acc = self.gte_mac_check(index, acc + m * v)
        return acc

    def gte_divide(self):
        h, sz3 = self.gte[32 + 26] & 0xFFFF, self.gte[19]
        if h < sz3 * 2:
            z = 16 - sz3.bit_length()
            n = h << z
            d = sz3 << z
            u = self.UNR[(d - 0x7FC0) >> 7] + 0x101
            d = (0x2000080 - d * u) >> 8
            d = (0x0000080 + d * u) >> 8
            return min(0x1FFFF, (n * d + 0x8000) >> 16)
        self.gte_flag(17)
        return 0x1FFFF

    def gte_rtp(self, vx, shift, lm, last):
        g, c = self.gte, self.gte[32:]
        rt, v = self.gte_matrix(0), self.gte_vector(vx)
        tr = [s32(c[5]), s32(c[6]), s32(c[7])]
        macs = [self.gte_row(k + 1, tr[k], rt[k], v) for k in range(3)]
        self.gte_set_mac_ir(1, macs[0], shift, lm)
        self.gte_set_mac_ir(2, macs[1], shift, lm)
        mac3 = s32(macs[2] >> shift)
        g[27] = mac3 & M32
        if not -0x8000 <= macs[2] >> 12 <= 0x7FFF:       # IR3's flag: MAC3 >> 12, lm=0
            self.gte_flag(22)
        g[11] = min(max(mac3, 0 if lm else -0x8000), 0x7FFF) & M32
        g[16], g[17], g[18] = g[17], g[18], g[19]
        g[19] = self.gte_sat(macs[2] >> 12, 0, 0xFFFF, 18)
        n = self.gte_divide()
        ir1, ir2 = s32(g[9]), s32(g[10])
        sx = self.gte_sat(self.gte_mac0_check(n * ir1 + s32(c[24])) >> 16, -0x400, 0x3FF, 14)
        sy = self.gte_sat(self.gte_mac0_check(n * ir2 + s32(c[25])) >> 16, -0x400, 0x3FF, 13)
        g[12], g[13], g[14] = g[13], g[14], ((sy & 0xFFFF) << 16) | (sx & 0xFFFF)
        if last:
            depth = self.gte_mac0_check(n * s16(c[27]) + s32(c[28]))
            g[24] = depth & M32
            g[8] = self.gte_sat(depth >> 12, 0, 0x1000, 12) & M32

    # Colour and lighting commands: opcode -> vertex count
    GTE_COLOUR = {0x1E: 1, 0x20: 3, 0x1B: 1, 0x3F: 3, 0x13: 1, 0x16: 3, 0x1C: 1, 0x14: 1,
                  0x29: 1, 0x10: 1, 0x2A: 3, 0x11: 1, 0x3D: 1, 0x3E: 1}

    def gte_matvec(self, mx, translation, vector, shift, lm):
        m = self.gte_matrix(mx)
        macs = [self.gte_row(k + 1, translation[k], m[k], vector) for k in range(3)]
        for k in range(3):
            self.gte_set_mac_ir(k + 1, macs[k], shift, lm)

    def gte_ir(self):
        return [s32(self.gte[9]), s32(self.gte[10]), s32(self.gte[11])]

    def gte_rgb_times_ir(self):
        rgbc, ir = self.gte[6], self.gte_ir()
        return [((rgbc >> (8 * k)) & 0xFF) * ir[k] << 4 for k in range(3)]

    def gte_interpolate(self, values, shift, lm):
        """MAC = MAC + (FC - MAC) * IR0, from MAC = values (psx-spx's depth cue)."""
        c = self.gte[32:]
        fc = [s32(c[21]), s32(c[22]), s32(c[23])]
        for k in range(3):
            self.gte_set_mac_ir(k + 1, self.gte_mac_check(k + 1, (fc[k] << 12) - values[k]),
                                shift, False)
        ir, ir0 = self.gte_ir(), s32(self.gte[8])
        for k in range(3):
            self.gte_set_mac_ir(k + 1, self.gte_mac_check(k + 1, ir[k] * ir0 + values[k]),
                                shift, lm)

    def gte_push_rgb(self):
        g = self.gte
        colour = (g[6] >> 24) << 24
        for k in range(3):
            colour |= self.gte_sat(s32(g[25 + k]) >> 4, 0, 0xFF, 21 - k) << (8 * k)
        g[20], g[21], g[22] = g[21], g[22], colour

    def gte_colour(self, opcode, shift, lm):
        c = self.gte[32:]
        bk = [s32(c[13]), s32(c[14]), s32(c[15])]
        for vertex in range(self.GTE_COLOUR[opcode]):
            if opcode in (0x1E, 0x20, 0x1B, 0x3F, 0x13, 0x16):     # light matrix
                self.gte_matvec(1, [0, 0, 0], self.gte_vector(vertex), shift, lm)
            if opcode in (0x1E, 0x20, 0x1B, 0x3F, 0x13, 0x16, 0x1C, 0x14):  # colour matrix
                self.gte_matvec(2, bk, self.gte_ir(), shift, lm)
            if opcode in (0x1B, 0x3F, 0x1C):                       # NCCS, NCCT, CC
                values = self.gte_rgb_times_ir()
                for k in range(3):
                    self.gte_set_mac_ir(k + 1, self.gte_mac_check(k + 1, values[k]), shift, lm)
            elif opcode in (0x13, 0x16, 0x14, 0x29):               # NCDS, NCDT, CDP, DCPL
                self.gte_interpolate(self.gte_rgb_times_ir(), shift, lm)
            elif opcode in (0x10, 0x2A):                           # DPCS, DPCT
                colour = self.gte[6] if opcode == 0x10 else self.gte[20]
                self.gte_interpolate([((colour >> (8 * k)) & 0xFF) << 16 for k in range(3)],
                                     shift, lm)
            elif opcode == 0x11:                                   # INTPL
                self.gte_interpolate([ir << 12 for ir in self.gte_ir()], shift, lm)
            elif opcode in (0x3D, 0x3E):                           # GPF, GPL
                ir, ir0 = self.gte_ir(), s32(self.gte[8])
                for k in range(3):
                    base = s32(self.gte[25 + k]) << shift if opcode == 0x3E else 0
                    self.gte_set_mac_ir(k + 1, self.gte_mac_check(k + 1, ir[k] * ir0 + base),
                                        shift, lm)
            self.gte_push_rgb()

    def gte_command(self, command, pc):
        g, c = self.gte, self.gte[32:]
        opcode, sf, lm = command & 0x3F, (command >> 19) & 1, (command >> 10) & 1
        mx, vx, cv = (command >> 17) & 3, (command >> 15) & 3, (command >> 13) & 3
        shift = 12 * sf
        self.gte_flags = 0
        if opcode == 0x01:                                # RTPS
            self.gte_rtp(0, shift, lm, True)
        elif opcode == 0x30:                              # RTPT
            for vertex in range(3):
                self.gte_rtp(vertex, shift, lm, vertex == 2)
        elif opcode == 0x06:                              # NCLIP
            sx = [s16(g[12 + k]) for k in range(3)]
            sy = [s16(g[12 + k] >> 16) for k in range(3)]
            value = (sx[0] * sy[1] + sx[1] * sy[2] + sx[2] * sy[0]
                     - sx[0] * sy[2] - sx[1] * sy[0] - sx[2] * sy[1])
            g[24] = self.gte_mac0_check(value) & M32
        elif opcode in (0x2D, 0x2E):                      # AVSZ3, AVSZ4
            if opcode == 0x2D:
                value = s16(c[29]) * (g[17] + g[18] + g[19])
            else:
                value = s16(c[30]) * (g[16] + g[17] + g[18] + g[19])
            g[24] = self.gte_mac0_check(value) & M32
            g[7] = self.gte_sat(value >> 12, 0, 0xFFFF, 18)
        elif opcode == 0x28:                              # SQR
            for k in range(1, 4):
                ir = s32(g[8 + k])
                self.gte_set_mac_ir(k, self.gte_mac_check(k, ir * ir), shift, lm)
        elif opcode == 0x0C:                              # OP
            d1, d2, d3 = s16(c[0]), s16(c[2]), s16(c[4])
            ir1, ir2, ir3 = s32(g[9]), s32(g[10]), s32(g[11])
            for k, value in ((1, ir3 * d2 - ir2 * d3), (2, ir1 * d3 - ir3 * d1),
                             (3, ir2 * d1 - ir1 * d2)):
                self.gte_set_mac_ir(k, self.gte_mac_check(k, value), shift, lm)
        elif opcode in self.GTE_COLOUR:
            self.gte_colour(opcode, shift, lm)
        elif opcode == 0x12:                              # MVMVA
            m, v = self.gte_matrix(mx), self.gte_vector(vx)
            if cv == 2:                                   # FC: bugged (DuckStation)
                for k in range(3):
                    partial = self.gte_mac_check(k + 1, (s32(c[21 + k]) << 12) + m[k][0] * v[0])
                    self.gte_sat(s32(partial >> shift), -0x8000, 0x7FFF, 24 - k)
                    value = self.gte_mac_check(k + 1, m[k][1] * v[1] + m[k][2] * v[2])
                    self.gte_set_mac_ir(k + 1, value, shift, lm)
            else:
                t = [[s32(c[5]), s32(c[6]), s32(c[7])], [s32(c[13]), s32(c[14]), s32(c[15])],
                     None, [0, 0, 0]][cv]
                macs = [self.gte_row(k + 1, t[k], m[k], v) for k in range(3)]
                for k in range(3):
                    self.gte_set_mac_ir(k + 1, macs[k], shift, lm)
        else:
            raise CpuError(f"GTE command {opcode:02x} ({command:07x}) at {pc:08x} is not modeled")
        flags = self.gte_flags & 0x7FFFF000
        g[63] = flags | (0x80000000 if flags & 0x7F87E000 else 0)

    def divide_signed(self, num_u, den_u):
        num, den = s32(num_u), s32(den_u)
        if den == 0:
            self.lo = M32 if num >= 0 else 1
            self.hi = num_u
        elif num_u == 0x80000000 and den == -1:
            self.lo = 0x80000000
            self.hi = 0
        else:
            quotient = abs(num) // abs(den)
            if (num < 0) != (den < 0):
                quotient = -quotient
            self.lo = quotient & M32
            self.hi = (num - quotient * den) & M32

    def execute_load(self, op, rs, rt, simm, pc):
        addr = (self.rd(rs) + simm) & M32
        self.check_data_address(addr, {33: 2, 37: 2, 35: 4}.get(op, 1), store=False)
        self.load_lane = addr & 3 if op not in (34, 35) else 0     # the first byte read
        word = self.load_word(addr & ~3)
        shift = (addr & 3) * 8
        if op == 32:
            value = s32(((word >> shift) & 0xFF) << 24) >> 24
        elif op == 36:
            value = (word >> shift) & 0xFF
        elif op == 33:
            value = s32(((word >> shift) & 0xFFFF) << 16) >> 16
        elif op == 37:
            value = (word >> shift) & 0xFFFF
        elif op == 35:
            value = word
        else:
            # LWL/LWR merge with rt, taking a pending load of rt if there is one.
            current = self.ld_val if rt and rt == self.ld_reg else self.r[rt]
            if op == 34:
                mask = 0x00FFFFFF >> shift
                value = (current & mask) | ((word << (24 - shift)) & M32)
            else:
                mask = (0xFFFFFF00 << (24 - shift)) & M32
                value = (current & mask) | (word >> shift)
        self.wr_load(rt, value)

    def execute_store(self, op, rs, rt, simm, pc):
        addr = (self.rd(rs) + simm) & M32
        value = self.rd(rt)
        offset = addr & 3
        shift = offset * 8
        self.check_data_address(addr, {41: 2, 43: 4}.get(op, 1), store=True)
        if op == 40:
            self.store(addr, (value & 0xFF) << shift, 1 << offset)
        elif op == 41:
            self.store(addr, (value & 0xFFFF) << shift, 3 << offset)
        elif op == 43:
            self.store(addr, value, 0xF)
        elif op == 42:
            self.store(addr, value >> (24 - shift), (1 << (offset + 1)) - 1)
        else:
            self.store(addr, (value << shift) & M32, (0xF << offset) & 0xF)


#--------------------------------------------------------------------------------------
# Disassembler (diagnostics only)
#--------------------------------------------------------------------------------------
def disassemble(ins, pc):
    op = ins >> 26
    rs, rt, rd = (ins >> 21) & 31, (ins >> 16) & 31, (ins >> 11) & 31
    sa, fn, imm = (ins >> 6) & 31, ins & 63, ins & 0xFFFF
    n = lambda r: "$" + REG_NAMES[r]
    btarget = (pc + 4 + (s16(imm) << 2)) & M32
    if ins == 0:
        return "nop"
    if op == 0:
        special = {0x00: "sll", 0x02: "srl", 0x03: "sra"}
        variable = {0x04: "sllv", 0x06: "srlv", 0x07: "srav"}
        three = {0x20: "add", 0x21: "addu", 0x22: "sub", 0x23: "subu", 0x24: "and",
                 0x25: "or", 0x26: "xor", 0x27: "nor", 0x2A: "slt", 0x2B: "sltu"}
        if fn in special:
            return f"{special[fn]} {n(rd)},{n(rt)},{sa}"
        if fn in variable:
            return f"{variable[fn]} {n(rd)},{n(rt)},{n(rs)}"
        if fn in three:
            return f"{three[fn]} {n(rd)},{n(rs)},{n(rt)}"
        if fn == 0x08:
            return f"jr {n(rs)}"
        if fn == 0x09:
            return f"jalr {n(rd)},{n(rs)}"
        if fn in (0x10, 0x12):
            return f"{'mfhi' if fn == 0x10 else 'mflo'} {n(rd)}"
        if fn in (0x11, 0x13):
            return f"{'mthi' if fn == 0x11 else 'mtlo'} {n(rs)}"
        muldiv = {0x18: "mult", 0x19: "multu", 0x1A: "div", 0x1B: "divu"}
        if fn in muldiv:
            return f"{muldiv[fn]} {n(rs)},{n(rt)}"
        return {0x0C: "syscall", 0x0D: "break"}.get(fn, f".word 0x{ins:08x}")
    if op == 1:
        name = {0: "bltz", 1: "bgez", 0x10: "bltzal", 0x11: "bgezal"}.get(rt, "regimm?")
        return f"{name} {n(rs)},0x{btarget:08x}"
    if op in (2, 3):
        target = ((pc + 4) & 0xF0000000) | ((ins & 0x03FFFFFF) << 2)
        return f"{'j' if op == 2 else 'jal'} 0x{target:08x}"
    if op in (4, 5):
        return f"{'beq' if op == 4 else 'bne'} {n(rs)},{n(rt)},0x{btarget:08x}"
    if op in (6, 7):
        return f"{'blez' if op == 6 else 'bgtz'} {n(rs)},0x{btarget:08x}"
    if op == 16:
        if rs == 0:
            return f"mfc0 {n(rt)},${rd}"
        if rs == 4:
            return f"mtc0 {n(rt)},${rd}"
        if rs & 0x10 and fn == 0x10:
            return "rfe"
        return f"cop0 0x{ins & 0x1FFFFFF:07x}"
    if op == 18 and rs in (0, 2, 4, 6):
        name = {0: "mfc2", 2: "cfc2", 4: "mtc2", 6: "ctc2"}[rs]
        return f"{name} {n(rt)},${rd}"
    if op in (17, 18, 19):
        return f"cop{op - 16} 0x{ins & 0x3FFFFFF:07x}"
    if op in (50, 58):
        return f"{'lwc2' if op == 50 else 'swc2'} ${rt},{s16(imm)}({n(rs)})"
    immediate = {8: "addi", 9: "addiu", 10: "slti", 11: "sltiu"}
    logical = {12: "andi", 13: "ori", 14: "xori"}
    if op in immediate:
        return f"{immediate[op]} {n(rt)},{n(rs)},{s16(imm)}"
    if op in logical:
        return f"{logical[op]} {n(rt)},{n(rs)},0x{imm:04x}"
    if op == 15:
        return f"lui {n(rt)},0x{imm:04x}"
    memory = {32: "lb", 33: "lh", 34: "lwl", 35: "lw", 36: "lbu", 37: "lhu", 38: "lwr",
              40: "sb", 41: "sh", 42: "swl", 43: "sw", 46: "swr"}
    if op in memory:
        return f"{memory[op]} {n(rt)},{s16(imm)}({n(rs)})"
    return f".word 0x{ins:08x}"


#--------------------------------------------------------------------------------------
# Trace files
#--------------------------------------------------------------------------------------
def format_event(event):
    if event[0] == "I":
        word = "--------" if event[2] is None else f"{event[2]:08x}"
        return f"I {event[1]:08x} {word}"
    if event[0] == "R":
        return f"R {event[1]:02d} {event[2]:08x} {event[3]:08x}"
    if event[0] == "X":
        return f"X {event[1]:02d} {event[2]} {event[3]:08x} {event[4]:08x}"
    if event[0] == "A":
        return f"A {event[1]:04x} {event[2]:04x}"
    return f"S {event[1]:08x} {event[2]:x} {event[3]:08x} {event[4]:08x}"


EXC_NAMES = {0: "Int", 4: "AdEL", 5: "AdES", 6: "IBE", 7: "DBE", 8: "Syscall", 9: "Bp",
             10: "RI", 11: "CpU", 12: "Ov"}


def interrupt_points(path, fpa=False):
    """Instruction counts at which a trace takes interrupts (I records before each).
    With fpa, an R3010 trap is left out: it is an Int entry at an FP operation that
    retired (the last I record is the instruction EPC names, or the delay slot after
    it), which the model raises itself; an interrupt never retires its instruction."""
    points, count, last_pc = [], 0, None
    with open(path, encoding="ascii") as handle:
        for line in handle:
            if line.startswith("I "):
                count += 1
                last_pc = int(line.split()[1], 16)
            elif line.startswith("X ") and int(line.split()[1]) == EXC_INT:
                fields = line.split()
                epc = int(fields[3], 16)
                at = (epc + 4) & M32 if fields[2] == "1" else epc
                if not (fpa and last_pc == at):
                    points.append(count)
    return points


def timing_records(path, skip=()):
    """The RTL trace's T cycles, in order, its Q cycles by instruction count, the
    cycle of its end-of-test store (E; None if there is none), its DMA records
    (cycle, "B", "D" or "C", channel, data), its Random values (W) and the edges of its
    SPU FIFO moves (F), in order."""
    stamps, cycles, count, end, dma, randoms, ff = [], {}, 0, None, [], [], []
    with open(path, encoding="ascii") as handle:
        for line in handle:
            if line.startswith("I "):
                count += 1
            elif line.startswith("T "):
                stamps.append(int(line.split()[1]))
            elif line.startswith("Q ") and count not in skip:
                cycles[count] = int(line.split()[1])
            elif line.startswith("E "):
                end = int(line.split()[1])
            elif line.startswith("D "):
                fields = line.split()
                dma.append((int(fields[1]), "D", int(fields[2]), int(fields[3], 16)))
            elif line.startswith("C ") or line.startswith("B "):
                fields = line.split()
                dma.append((int(fields[1]), fields[0], int(fields[2]), None))
            elif line.startswith("W "):
                randoms.append(int(line.split()[1]))
            elif line.startswith("F "):
                ff.append(int(line.split()[1]))
    return stamps, cycles, end, dma, randoms, ff


def read_trace(path):
    """Return the I, R and S streams of a trace file as lists of tuples."""
    streams = {"I": [], "R": [], "S": [], "X": [], "A": []}
    with open(path, encoding="ascii") as handle:
        for number, line in enumerate(handle, 1):
            fields = line.split()
            if not fields or fields[0].startswith("#"):
                continue
            kind = fields[0]
            if kind == "I":
                word = None if fields[2] == "--------" else int(fields[2], 16)
                streams["I"].append((int(fields[1], 16), word))
            elif kind == "X":
                streams["X"].append((int(fields[1]), int(fields[2]), int(fields[3], 16),
                                     int(fields[4], 16)))
            elif kind == "R":
                pc = int(fields[3], 16) if len(fields) > 3 else None
                streams["R"].append((int(fields[1]), int(fields[2], 16), pc))
            elif kind == "S":
                pc = int(fields[4], 16) if len(fields) > 4 else None
                streams["S"].append((int(fields[1], 16), int(fields[2], 16),
                                     int(fields[3], 16), pc))
            elif kind == "A":
                streams["A"].append((int(fields[1], 16), int(fields[2], 16)))
            elif kind not in ("T", "Q", "E", "B", "D", "C", "W", "F"):  # timing records: not compared
                raise SystemExit(f"{path}:{number}: unknown trace record {kind!r}")
    return streams


def compare_traces(ref_path, rtl_path, context=6):
    """Check the RTL trace against the reference. Returns a list of failure messages.

    The reference stops at the end-of-test store. The RTL trace may run on past it in
    the I and R streams (instructions that entered the pipeline after the store), so
    the reference must be a prefix of those; the S streams must match exactly.
    """
    ref = read_trace(ref_path)
    rtl = read_trace(rtl_path)
    failures = []

    def describe_i(stream, index):
        lines = []
        for k in range(max(0, index - context), min(len(stream), index + 1)):
            pc, ins = stream[k]
            marker = ">>" if k == index else "  "
            if ins is None:
                lines.append(f"    {marker} #{k:<6d} {pc:08x}: --------  (fetch faulted)")
            else:
                lines.append(f"    {marker} #{k:<6d} {pc:08x}: {ins:08x}  {disassemble(ins, pc)}")
        return "\n".join(lines)

    for k, ref_event in enumerate(ref["I"]):
        if k >= len(rtl["I"]):
            failures.append(f"I stream: RTL stops after {len(rtl['I'])} instructions; "
                            f"the reference executes {len(ref['I'])}")
            break
        rtl_pc, rtl_ins = rtl["I"][k]
        if rtl_pc != ref_event[0] or (ref_event[1] is not None and rtl_ins != ref_event[1]):
            failures.append(
                f"I stream: instruction #{k} differs\n  reference:\n{describe_i(ref['I'], k)}"
                f"\n  RTL:\n{describe_i(rtl['I'], k)}")
            break

    for k, (reg, value, pc) in enumerate(ref["R"]):
        if k >= len(rtl["R"]):
            failures.append(f"R stream: RTL stops after {len(rtl['R'])} register writes; "
                            f"the reference makes {len(ref['R'])}")
            break
        rtl_reg, rtl_value, _ = rtl["R"][k]
        if (rtl_reg, rtl_value) != (reg, value):
            source = ""
            if pc is not None:
                ins = next((i for p, i in ref["I"] if p == pc), 0)
                source = f" (written by {pc:08x}: {disassemble(ins, pc)})"
            failures.append(
                f"R stream: write #{k} differs{source}\n"
                f"    reference: ${REG_NAMES[reg]} <= {value:08x}\n"
                f"    RTL:       ${REG_NAMES[rtl_reg]} <= {rtl_value:08x}")
            break

    for k in range(max(len(ref["S"]), len(rtl["S"]))):
        ref_store = ref["S"][k][:3] if k < len(ref["S"]) else None
        rtl_store = rtl["S"][k][:3] if k < len(rtl["S"]) else None
        if ref_store != rtl_store:
            fmt = lambda s: "none" if s is None else f"[{s[0]:08x}] be={s[1]:x} {s[2]:08x}"
            source = ""
            if k < len(ref["S"]) and ref["S"][k][3] is not None:
                pc = ref["S"][k][3]
                ins = next((i for p, i in ref["I"] if p == pc), 0)
                source = f" (reference store from {pc:08x}: {disassemble(ins, pc)})"
            failures.append(f"S stream: store #{k} differs{source}\n"
                            f"    reference: {fmt(ref_store)}\n    RTL:       {fmt(rtl_store)}")
            break

    def describe_x(event):
        code, bd, epc, badvaddr = event
        return (f"{EXC_NAMES.get(code, code)} (code {code}), BD={bd}, EPC={epc:08x}, "
                f"BadVAddr={badvaddr:08x}")

    for k, ref_x in enumerate(ref["X"]):
        if k >= len(rtl["X"]):
            failures.append(f"X stream: RTL takes {len(rtl['X'])} exceptions; the reference "
                            f"takes {len(ref['X'])}, the next being {describe_x(ref_x)}")
            break
        if rtl["X"][k] != ref_x:
            failures.append(f"X stream: exception #{k} differs\n"
                            f"    reference: {describe_x(ref_x)}\n"
                            f"    RTL:       {describe_x(rtl['X'][k])}")
            break

    # Audio: the RTL logs a sample when its frame is finished, so one the reference
    # computed by the end-of-test store may not have been logged yet
    ref_a, rtl_a = ref["A"], rtl["A"]
    if not 0 <= len(ref_a) - len(rtl_a) <= 1:
        failures.append(f"A stream: the RTL gives {len(rtl_a)} audio samples, the reference "
                        f"{len(ref_a)}")
    for k, sample in enumerate(rtl_a[:len(ref_a)]):
        if sample != ref_a[k]:
            failures.append(f"A stream: sample #{k} differs\n"
                            f"    reference: L {ref_a[k][0]:04x} R {ref_a[k][1]:04x}\n"
                            f"    RTL:       L {sample[0]:04x} R {sample[1]:04x}")
            break

    if not rtl["S"] or rtl["S"][-1][0] != TB_CTRL:
        failures.append("RTL trace has no end-of-test store")
    return failures, ref, rtl


#--------------------------------------------------------------------------------------
# Command line
#--------------------------------------------------------------------------------------
def build_cpu(bios_hex, ram_hex, fpa=False, tlb=False):
    memory = Memory()
    memory.load_hex(bios_hex, "bios")
    if ram_hex:
        memory.load_hex(ram_hex, "ram")
    return Cpu(memory, fpa=fpa, tlb=tlb)


def command_run(args):
    cpu = build_cpu(args.bios, args.ram, args.fpa, args.tlb)
    error = None
    try:
        cpu.run(args.max_steps)
    except CpuError as exc:
        error = str(exc)
    with open(args.trace, "w", encoding="ascii") as handle:
        handle.write(f"# ps1_mips_ref trace: {args.bios}\n")
        for event in cpu.events:
            handle.write(format_event(event) + "\n")
    if cpu.hazards:
        pc, reg = cpu.hazards[0]
        print(f"{args.name}: {len(cpu.hazards)} load-delay hazard(s), first at {pc:08x} "
              f"(${REG_NAMES[reg]} read in its load's delay slot)")
    if error:
        print(f"{args.name}: reference model stopped: {error}")
        return 1
    if cpu.hazards and args.hazards == "error":
        print(f"{args.name}: {len(cpu.hazards)} load-delay hazard(s)")
        return 1
    if cpu.status != 0 and not args.allow_fail_status:
        print(f"{args.name}: program reports failure status {cpu.status:#x} on the reference model")
        return 1
    print(f"{args.name}: reference model: {cpu.steps} instructions, status {cpu.status:#x}")
    return 0


def command_compare(args):
    failures, ref, rtl = compare_traces(args.ref, args.rtl)
    if failures:
        for failure in failures:
            print(f"{args.name}: FAIL {failure}")
        return 1
    print(f"{args.name}: PASS trace matches: {len(ref['I'])} instructions, "
          f"{len(ref['R'])} register writes, {len(ref['S'])} stores")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    run = sub.add_parser("run", help="execute a program and write its reference trace")
    run.add_argument("--bios", required=True, help="BIOS image ($readmemh words)")
    run.add_argument("--ram", help="optional main-RAM image ($readmemh words)")
    run.add_argument("--trace", required=True, help="trace file to write")
    run.add_argument("--max-steps", type=int, default=1_000_000)
    run.add_argument("--fpa", action="store_true",
                     help="model an R3010 FPA (mips32_1 R3000A mode with FPU_ENABLE = 1)")
    run.add_argument("--tlb", action="store_true",
                     help="model the R3000 TLB (mips32_1 R3000A mode with TLB_ENABLE = 1)")
    run.add_argument("--hazards", choices=("warn", "error"), default="warn",
                     help="what to do when the program reads a load's target in its delay "
                          "slot (error: for a core that interlocks loads)")
    run.add_argument("--allow-fail-status", action="store_true",
                     help="accept a nonzero end-of-test status")
    run.add_argument("--name", default="ps1_mips_ref")
    run.set_defaults(func=command_run)

    compare = sub.add_parser("compare", help="check an RTL trace against a reference trace")
    compare.add_argument("--ref", required=True)
    compare.add_argument("--rtl", required=True)
    compare.add_argument("--name", default="ps1_mips_ref")
    compare.set_defaults(func=command_compare)

    args = parser.parse_args()
    sys.exit(args.func(args))


if __name__ == "__main__":
    main()
