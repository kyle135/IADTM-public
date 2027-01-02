#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Saturn SH-2 reference interpreter (with an SH-1 switch) and trace checker.

This is the Gate 1 reference model for hit_sh2 (doc/SS_GATES.md), built the way the
PS1's sw/tools/ps1_mips_ref.py is for mips32_1: it executes a program image one
instruction at a time, as the Hitachi SH-1/SH-2 Programming Manual describes, and
writes an event trace that an RTL bench writes too, so the two can be compared.

Trace records, one per line, in program order, the same kinds as the PS1's
(ps1_mips_ref.py and hvl/ps1_cpu_trace_monitor.sv), so read_trace and compare_traces
work the same way:

    I <pc> <op>               an instruction executed (or faulted): the 16-bit opcode,
                              or "----" when its fetch faulted; a delay-slot
                              instruction comes right after its branch
    R <reg> <value> [<pc>]    a register write: 0-15 for R0-R15, or sr, gbr, vbr,
                              mach, macl, pr; every write, also one that leaves the
                              value unchanged (an instruction that sets T writes sr).
                              The optional pc is the writing instruction's, for
                              messages only
    S <word> <be> <data> [<pc>]
                              a store on the bus: the A26-A0 longword address (the
                              address on o_bus_adr, the same for cached and
                              cache-through addresses), the byte enables (bit 3 =
                              D31-D24: big-endian, so a byte at a multiple of 4 is
                              lane 3), and the data with disabled lanes zeroed
    X <vec> <pc> <sr> [irl<level>|nmi|<module source>|dmaae]
                              an exception or interrupt was taken: the vector number
                              (decimal), and the PC and SR pushed on the stack. An
                              interrupt adds its source: irl1-irl15 (the IRL level),
                              nmi, or an on-chip module's (MODULE_SOURCES); for IRL the
                              vector is the one the system answered in the external
                              vector fetch; dmaae marks a DMA address error (vector 10)
    V <addr> <size> <value>   an on-chip register read (H'FFFFFE00 up, not an address
                              error): the address, the size in bytes, and the value
                              read, zero-extended
    D <ch> <addr> <size> <value>
                              a write the DMAC made: the channel, the full address,
                              the size in bytes and the value, zero-extended

Numbers are hex except the R register number, the X vector, the V and D sizes and the
D channel. compare_traces compares the six streams (I, R, S, X, V, D) separately, as
the PS1's does: the RTL may run past the reference's SLEEP in the I, R and V streams
(instructions already in its pipeline), so the reference must be a prefix of those; S
and X must match exactly; D must match exactly for each channel, but the two channels'
writes are not compared with each other's order.

The DMAC (Saturn Gate 2, HM section 9): SAR, DAR, TCR and CHCR of both channels
(H'FFFFFF80-9C) and DMAOR (H'FFFFFFB0), 32-bit only and volatile (replayed), and DRCR0/1
(H'FFFFFE71/72, bytes). A channel's whole transfer runs as soon as a register write or
a DREQ pin change (run --dreq-pin, applied like the NMI pin) lets it start, choosing
between channels as the RTL does (fixed priority, or round robin with channel 1 first
after reset: VERIFY N); the programs wait for TE before reading what it wrote. Its
reads and writes bypass the cache. A 16-byte unit writes DAR + 0, 4, 8, 12 unless DM is
fixed (VERIFY O). An address error skips that access (a read gives 0), sets AE after
the unit and stops the channels; the model owes a vector 10 exception, taken where the
RTL's dmaae X record says (or at the next boundary without an RTL trace). An NMI sets
NMIF. Single address mode (TA = 1) never transfers, as in the RTL.

Replayed reads (Saturn Gate 2): some on-chip registers change with time (VOLATILE: the
FRT's FTCSR, FRC and ICR, the WDT's registers, the BSC's RTCSR and RTCNT, the DMAC's
longword registers), which an instruction-level model cannot know. Given an RTL trace
(run --rtl-trace), the model takes each on-chip read's V record in order, checks
that its address and size are the model's own read's, and for a volatile register
uses the RTL's value. For every other register the V streams are simply compared.

SH1 switch (--sh1, SH2(sh1=True)): the SH-1 instruction set, which is the SH-2's minus
DMULS.L, DMULU.L, MUL.L, MAC.L, DT, BF/S, BT/S, BRAF and BSRF. Each raises the general
illegal instruction exception (vector 4), or the slot-illegal one (vector 6) in a delay
slot, as any undefined opcode does. The model is instruction-level: cycle counts,
including the SH-1's multiply and MAC timing, are checked by the RTL benches against the
manuals, not here. The selftest checks the legal opcode set of both modes against GNU
binutils' disassembler (sh-elf-objdump -m sh / -m sh2), opcode by opcode.

What the model follows:
  * Reset: PC and R15 from vectors 0 and 1 (addresses 0 and 4), SR = 0x000000F0, VBR
    = 0; every other register is 0 (the RTL bench must reset them to 0 too). Reset
    writes are not traced.
  * SR keeps M, Q, I3-I0, S and T (mask 0x3F3).
  * Delayed branches (BRA, BSR, BRAF, BSRF, JMP, JSR, RTS, RTE, BT/S and BF/S taken):
    the slot instruction runs, then the PC is the target, computed before the slot.
    A branch, TRAPA or an illegal opcode in a slot raises slot illegal with the
    branch's jump address pushed (SH7604 HM 4.5.3, table 4.11). In a slot, MOV.W and
    MOV.L @(disp,PC) and MOVA take PC = the branch target + 2 (PM 6.33, 6.36). BT/S
    and BF/S not taken have no slot.
  * Exceptions push SR, then PC (R15 - 4 and R15 - 8), and fetch the vector from VBR +
    4 x vector. General illegal pushes the illegal instruction's address; TRAPA the
    next instruction's.
  * Address errors (vector 9): a word access at an odd address, a longword access not
    at a multiple of 4, or a fetch from an odd PC. A data address error lets the
    instruction complete, register updates included, and is taken after it (after
    the delay slot when it comes from a delayed branch or its slot), pushing the next
    instruction's address: the branch target after a slot (HM 4.3.2, 4.6.1, table
    4.11). The manual leaves the faulting access's data undefined; the model's choice
    is that a faulting read returns 0 and a faulting write changes nothing and writes
    no S record. A fetch from an odd PC pushes that PC.
  * MAC (PM 6.28-6.31): MAC.W with S = 1 saturates MACL to 32 bits; on overflow the
    SH-1 also sets MACH bit 0, the SH-2 leaves MACH alone. MAC.L with S = 1 adds to
    the low 48 bits of MAC as a signed 48-bit value and saturates to
    H'FFFF800000000000-H'00007FFFFFFFFFFF. On the SH-1 (SH1 switch) MAC is 42 bits:
    MACH keeps bits 9-0 and copies bit 9 into bits 31-10, after MAC.W with S = 0 and
    after LDS/LDS.L to MACH.
  * Memory: areas 0 (0x0xxxxxxx, cached), 1 (0x2xxxxxxx, cache-through) and 7
    (0xExxxxxxx below the on-chip modules, I/O) reach the external bus at A26-A0, as
    on the SH7604. The cache (class Cache, HM section 8) keeps its tags, valid bits,
    LRU and 4 KB of data, with CCR at H'FFFFFE92: with CE = 1 a read in area 0 looks
    in it and a miss fills the line, unless OD (data) or ID (instruction fetch) is
    set; a write always reaches memory and also writes a line that hits. The purge
    (2, 0x4xxxxxxx), address array (3, 0x6xxxxxxx) and data array (6, 0xCxxxxxxx)
    areas are the cache's own and never make a bus store. Instructions are fetched
    in program order, one per instruction; the RTL fetches longwords and ahead of the
    program, so the LRU of a set that holds code can differ between the two, and the
    programs that look at the cache keep their code out of it (sw/cpu/cache.S runs
    in the cache-through area). Of the on-chip module area (H'FFFFFE00-H'FFFFFFFF),
    the INTC, the DIVU, the FRT, the WDT, the BSC's registers, SBYCR, CCR, and the
    UBC and SCI stubs are modeled (below, and SH2._module_read); the DMAC arrives with
    Gate 2 step 4. Areas 4 and 5, the other on-chip modules, and an access outside
    the regions given (--region) stop the run with an error. The SH1 switch has no
    cache and keeps areas 0 and 1 only: the SH7034's own map, ROM, RAM and modules
    are not part of the core.
  * SLEEP ends the run.

Interrupts (HM section 5): NMI, IRL and the on-chip module interrupts. The model
keeps the INTC's registers (below) and arbitrates as table 5.4 and figure 5.5 do: NMI
first, then the highest priority level, an IRL before a module on the same level, and
modules in the table's order (DIVU, DMAC0, DMAC1, WDT ITI, BSC CMI, SCI ERI, RXI, TXI,
TEI, FRT ICI, OCI, OVI). An interrupt is accepted when its level is above SR.I3-I0,
NMI always, but never right after LDC, LDC.L, LDS, LDS.L, STC, STC.L, STS or STS.L
(HM 4.6, table 4.10). A module's level is its IPRA/IPRB field (0 masks it) and its
vector the 7-bit field of its vector register (VCRWDT, VCRA-VCRD; bits 6-0 of VCRDIV,
bits 7-0 of VCRDMA0/1). An IRL's level is the one on the pins; its vector is the auto
vector 64 + level / 2 while ICR.VECMD = 0 (table 5.3), or the one the system answers
in the external vector fetch while VECMD = 1. The user break interrupt is not modeled.

The request lines come from outside the model: the IRL and NMI pins, and the
modules, which are not modeled before Gate 2. The model learns them in one of two
ways, which can be combined:
  * Replay (replay_interrupts, run --rtl-trace): the RTL trace's interrupt X records
    give the instruction count (the number of I records before the X, delay-slot I
    records included), the source and the vector, and the model takes the same
    interrupt at the same count. It stops with an error if the SH-2 could not have
    taken it there: a level not above SR.I3-I0 (for a module, the level its IPR field
    gives now), right after an interrupt-disabled instruction, or a vector that is not
    the auto vector (IRL with VECMD = 0) or the module's VCR field. A branch and its
    delay slot are one step here, so the count between them never comes up as an
    instruction boundary, and a point there is an error too.
  * A request schedule (irl_schedule, nmi_schedule, module_schedule; run --irl
    STEP:LEVEL:VECTOR, --nmi STEP, --module STEP:SOURCE:0|1): what the bench drives,
    before instruction STEP (a step inside a branch and its slot takes effect at the
    next boundary). IRL is a level, held until the schedule changes it (level 0 =
    none; its vector is used only with VECMD = 1); a module request is held until the
    schedule clears it, as the module's flag is until software clears it. NMI is an
    edge, pending until taken. It comes either as a bare edge (nmi_schedule, --nmi
    STEP) or from the NMI pin's level (nmi_pin_schedule, --nmi-pin STEP:0|1): the pin
    is high unless the schedule says otherwise, a level at step 0 is the one at reset
    (no edge), and a later change requests an NMI if it is the edge ICR.NMIE selects
    (0 = falling, the reset value; 1 = rising) when it applies. ICR.NMIL reads the
    pin. A pin low at reset makes the reset a manual reset (HM 4.2): PC and SP come
    from vectors 2 and 3, H'08 and H'0C, and everything else is as at power-on (the
    BSC, UBC and FMR that it leaves alone are not modeled). Replay checks a replayed
    interrupt against the requests only if its own source is scheduled (NMI by --nmi
    or --nmi-pin, IRL by --irl, modules by --module), so a bench can pass the NMI pin
    and still replay IRLs it does not schedule.
    Without replay the model takes the winning interrupt at the first boundary where
    it is acceptable. With replay it checks each replayed interrupt against the
    requests and records how many instructions late it was (irq_latency), and records
    an interrupt that was acceptable but went away before the RTL took it
    (irq_missed), as the PS1 model does.
Taking an interrupt pushes SR and the PC of the next instruction like an exception,
then sets SR.I3-I0 to the level (15 for NMI), and fetches the vector from VBR + 4 x
vector. Its records: X (with the source: irl<level>, nmi, or the module source name,
e.g. frt-ovi), the two stack stores, R 15, R sr. It does not count as a step.

SLEEP waits for an interrupt (PM 6.59, HM 14.3.2): only one the CPU would accept
wakes it, and its X record follows the SLEEP's I record at the same count, saving the
address after the SLEEP, so RTE resumes there. The instruction count stands still
while the CPU sleeps, so a scheduled change after the SLEEP's count arrives during the
sleep: the model applies the schedule's next changes, one step at a time, until one
wakes it. With replay, the CPU wakes if the RTL trace takes an interrupt at the
SLEEP's count (the requests are then checked as at any boundary). If nothing wakes
it, the run ends there.

On-chip registers: the INTC's ICR (H'FFFFFEE0), IPRA (EE2), VCRWDT (EE4), IPRB
(H'FFFFFE60), VCRA-VCRD (E62-E68), all 16-bit with 8- and 16-bit access; VCRDIV
(H'FFFFFF0C, 16- and 32-bit access) and VCRDMA0/1 (H'FFFFFFA0/A8, 32-bit access).
The DIVU's (HM section 10): DVSR (H'FFFFFF00), DVDNT (FF04), DVCR (FF08, 16- and 32-bit
access), DVDNTH (FF10) and DVDNTL (FF14), the others 32-bit only. A write to DVDNT
(32/32: it also sets DVDNTL and sign-extends into DVDNTH) or DVDNTL (64/32) divides at
once; see SH2.divide and VERIFY D-F. DVCR.OVF with OVFIE requests the divu interrupt,
which the model computes itself (MODELLED_SOURCES), so replay checks the RTL's divu
interrupts against it with no schedule.
Table 4.6 makes some on-chip accesses address errors, handled as a misaligned access
is: a longword in H'FFFFFE00-FFFFFEFF, a byte in H'FFFFFF00-FFFFFFFF, and TAS.B
anywhere on chip; and, for the cache's areas, a PC-relative access (MOV.W and MOV.L
@(disp,PC)) to the purge or address array area, and TAS.B to the purge, address array
or data array area. Reserved bits read 0 and ignore writes; ICR.NMIL reads the NMI pin
(above). Reset
clears them all but NMIL (VCRDIV and VCRDMA, undefined on the chip, start at 0 here).
They are inside the CPU, so a write to one is not a bus store and has no S record. Any
other on-chip register, or an access size the table does not allow, stops the run with
an error. An instruction fetch from the on-chip area is an address error (table 4.6).

Sources: PM = Hitachi SH-1/SH-2 Programming Manual, 3rd edition (1995); HM = Hitachi
SH7604 Hardware Manual, ADE-602-085C Rev. 4.0. Where the two manuals, or a manual's
text and its pseudocode, disagree, the model follows the choice marked VERIFY in the
code; only the real chip can settle these:
  A. MAC.W with S = 1 on the SH-2: PM 6.31's text says an overflow sets MACH bit 0, its
     pseudocode sets it only on the SH-1. The model follows the pseudocode. Renesas'
     SH-1/SH-2/SH-DSP Software Manual (REJ09B0171, Rev. 5.00, 2004; SM below) keeps
     the same text but labels those pseudocode lines "For SH-1 CPU (these 2 lines not
     needed for SH-2 and SH-DSP CPU)" (SM 6.1.32), which supports the choice.
  B. MAC.L with S = 1: PM 6.29's pseudocode adds MACH & 0xFFFF as unsigned and
     saturates the negative side to MACH = H'00008000, MACL = 0, which disagrees with
     its own text (a signed 48-bit range with minimum H'FFFF800000000000). The model
     follows the text. SM 6.1.31 repeats both unchanged.
  C. What a faulting data access reads and writes (undefined in HM 4.3.2): the model's
     choice is stated above.
  D. The DIVU after an overflow: HM table 10.2 says DVDNTH, and DVDNTL with OVFIE = 1,
     hold "the results of operations until overflow generation is detected", which it
     does not give. The model keeps the dividend as written.
  E. DVDNT and DVDNTL are one register: HM 10.2.2 sets DVDNTL on a DVDNT write and
     puts the 32/32 quotient in DVDNT.
  F. A zero divisor's overflow takes the dividend's sign: a positive dividend gives
     H'7FFFFFFF with OVFIE = 0.
  G, H: see units/cpu/hit_sh2/doc/HIT_SH2_GATE2.md (SBYCR's reset value; the FRT
     and refresh counters' ranges).
  I. Two-way mode (CCR.TW) replaces way 2 when LRU bit 0 is 1, else way 3: the two
     ways' rows of HM table 8.4 with the other ways' bits left out.
  J. An LRU value that no row of table 8.4 selects (32 of the 64; HM 8.4.5 says to
     write only 0) replaces way 3.
  K. A cache-through write, and TAS.B's read, leave the LRU alone (HM 8.4.3 and 8.4.5
     name only cache-area read and write hits and fills).
  L. The address array's unused bits read 0; a read of the purge area gives 0 and
     purges nothing; A28-A12 are ignored in the data array area.
  M. A fill writes the tag and valid bit when the line is complete (HM 8.4.5 writes
     them first; only a reset in the middle of a fill tells the two apart).
  N-P: see units/cpu/hit_sh2/doc/HIT_SH2_GATE2.md (the DMAC).
  Q. WTCSR.OVF clears on a write of 0 whether or not it was read as 1 (HM 12.2.1 asks
     for the read). Star Wars Arcade (32X) restarts its interval timer in its ITI
     handler with H'A518 and never reads WTCSR; with the HM's rule its slave SH-2
     would take ITI again for ever. The model does not keep OVF (see the WDT below).
"""

import argparse
import sys

M32 = 0xFFFFFFFF
M64 = 0xFFFFFFFFFFFFFFFF
SR_MASK = 0x3F3
SR_T, SR_S, SR_Q, SR_M = 0x001, 0x002, 0x100, 0x200

VEC_ILLEGAL = 4
VEC_SLOT_ILLEGAL = 6
VEC_ADDRESS = 9
VEC_NMI = 11

# INTC registers (HM table 5.2): name -> (address, width, access sizes, writable bits)
INTC_REGS = {
    "icr":     (0xFFFFFEE0, 2, (1, 2), 0x0101),
    "ipra":    (0xFFFFFEE2, 2, (1, 2), 0xFFF0),
    "vcrwdt":  (0xFFFFFEE4, 2, (1, 2), 0x7F7F),
    "iprb":    (0xFFFFFE60, 2, (1, 2), 0xFF00),
    "vcra":    (0xFFFFFE62, 2, (1, 2), 0x7F7F),
    "vcrb":    (0xFFFFFE64, 2, (1, 2), 0x7F7F),
    "vcrc":    (0xFFFFFE66, 2, (1, 2), 0x7F7F),
    "vcrd":    (0xFFFFFE68, 2, (1, 2), 0x7F00),
    "vcrdiv":  (0xFFFFFF0C, 4, (2, 4), 0x0000FFFF),
    "vcrdma0": (0xFFFFFFA0, 4, (4,), 0x000000FF),
    "vcrdma1": (0xFFFFFFA8, 4, (4,), 0x000000FF),
}
ICR_NMIL, ICR_NMIE, ICR_VECMD = 0x8000, 0x0100, 0x0001

# DIVU registers (HM table 10.1), kept with the INTC's; VCRDIV is in INTC_REGS. DVDNT
# and DVDNTL are one register (VERIFY E): DVDNT reads and writes "dvdntl".
DIVU_REGS = {
    "dvsr":    (0xFFFFFF00, 4, (4,), M32),
    "dvdnt":   (0xFFFFFF04, 4, (4,), M32),
    "dvcr":    (0xFFFFFF08, 4, (2, 4), 0x00000003),
    "dvdnth":  (0xFFFFFF10, 4, (4,), M32),
    "dvdntl":  (0xFFFFFF14, 4, (4,), M32),
}
DVCR_OVF, DVCR_OVFIE = 0x1, 0x2
ONCHIP_REGS = {**INTC_REGS, **DIVU_REGS}

# The other on-chip modules (HM sections 6, 7, 11-14); see SH2._module_read/_write.
# Time-dependent registers, by address: their reads replay the RTL's value
VOLATILE = ({0xFFFFFE11, 0xFFFFFE12, 0xFFFFFE13, 0xFFFFFE18, 0xFFFFFE19,   # FRT
             0xFFFFFE80, 0xFFFFFE81, 0xFFFFFE83}                           # WDT
            | set(range(0xFFFFFFF0, 0xFFFFFFF8))                           # RTCSR, RTCNT
            | set(range(0xFFFFFF80, 0xFFFFFFA0))                           # SAR-CHCR 0/1
            | set(range(0xFFFFFFB0, 0xFFFFFFB4)))                          # DMAOR
# DMAC (HM table 9.2): channel c's SAR, DAR, TCR, CHCR at DMAC_BASE + 16c + 0/4/8/12
DMAC_BASE = 0xFFFFFF80
DMAOR = 0xFFFFFFB0
DRCR = (0xFFFFFE71, 0xFFFFFE72)
VEC_DMA_ADDRESS = 10
# BSC registers (HM table 7.2): name -> (longword address, writable bits, reset)
BSC_REGS = {
    "bcr1":  (0xFFFFFFE0, 0x1FF7, 0x03F0),
    "bcr2":  (0xFFFFFFE4, 0x00FC, 0x00FC),
    "wcr":   (0xFFFFFFE8, 0xFFFF, 0xAAFF),
    "mcr":   (0xFFFFFFEC, 0xFEFC, 0x0000),
    "rtcsr": (0xFFFFFFF0, 0x0078, 0x0000),
    "rtcnt": (0xFFFFFFF4, 0x00FF, 0x0000),
    "rtcor": (0xFFFFFFF8, 0x00FF, 0x0000),
}
# UBC stub: its 16-bit registers (HM table 6.1); the halfwords after BBRA, BBRB and
# BRCR read 0
UBC_CELLS = [0xFFFFFF40, 0xFFFFFF42, 0xFFFFFF44, 0xFFFFFF46, 0xFFFFFF48,
             0xFFFFFF60, 0xFFFFFF62, 0xFFFFFF64, 0xFFFFFF66, 0xFFFFFF68,
             0xFFFFFF70, 0xFFFFFF72, 0xFFFFFF74, 0xFFFFFF76, 0xFFFFFF78]
UBC_EMPTY = [0xFFFFFF4A, 0xFFFFFF6A, 0xFFFFFF7A]


def _module_reset():
    """The FRT, WDT, BSC, SBYCR, SCI and UBC state at reset."""
    return {
        "frt": {"tier": 0x01, "cclra": 0, "frc": 0, "ocra": 0xFFFF, "ocrb": 0xFFFF,
                "tcr": 0x00, "tocr": 0xE0, "icr": 0, "temp": 0},
        "wdt": {"wtcsr": 0x18, "wtcnt": 0, "rstcsr": 0x1F},
        "bsc": {name: reset for name, (_, _, reset) in BSC_REGS.items()},
        "sbycr": 0x00,
        "sci": {0xFFFFFE00: 0x00, 0xFFFFFE01: 0xFF, 0xFFFFFE02: 0x00, 0xFFFFFE03: 0xFF},
        "ubc": {a: 0 for a in UBC_CELLS},
        "dmac": {"sar": [0, 0], "dar": [0, 0], "tcr": [0, 0], "chcr": [0, 0],
                 "drcr": [0, 0], "dmaor": 0, "terd": [False, False], "aerd": False,
                 "nmird": False, "rr": 1, "hold": None, "pin": [1, 1],
                 "edge": [False, False], "bedge": [False, False]},
    }


# Module interrupt sources whose requests the model computes from its own state; replay
# checks their interrupts against it, schedule or not
MODELLED_SOURCES = {"divu"}

# On-chip module interrupt sources in default priority order (HM table 5.4):
# name -> (IPR register, level field shift, vector register, shift, vector mask)
MODULE_SOURCES = {
    "divu":    ("ipra", 12, "vcrdiv", 0, 0x7F),
    "dmac0":   ("ipra", 8, "vcrdma0", 0, 0xFF),
    "dmac1":   ("ipra", 8, "vcrdma1", 0, 0xFF),
    "wdt-iti": ("ipra", 4, "vcrwdt", 8, 0x7F),
    "bsc-cmi": ("ipra", 4, "vcrwdt", 0, 0x7F),
    "sci-eri": ("iprb", 12, "vcra", 8, 0x7F),
    "sci-rxi": ("iprb", 12, "vcra", 0, 0x7F),
    "sci-txi": ("iprb", 12, "vcrb", 8, 0x7F),
    "sci-tei": ("iprb", 12, "vcrb", 0, 0x7F),
    "frt-ici": ("iprb", 8, "vcrc", 8, 0x7F),
    "frt-oci": ("iprb", 8, "vcrc", 0, 0x7F),
    "frt-ovi": ("iprb", 8, "vcrd", 8, 0x7F),
}


def sx(value, bits):
    """Sign-extend the low `bits` of value to a Python int."""
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


class ModelError(Exception):
    """The program did something the model does not cover; the run stops."""


class CpuException(Exception):
    def __init__(self, vector, saved_pc):
        super().__init__(vector, saved_pc)
        self.vector = vector
        self.saved_pc = saved_pc & M32


class AddressError(Exception):
    def __init__(self, addr):
        super().__init__(addr)
        self.addr = addr


class Memory:
    """Physical memory as a list of (base, bytearray) regions, big-endian."""

    def __init__(self, regions):
        self.regions = [(base, bytearray(size)) for base, size in regions]

    def _find(self, addr, size):
        for base, buf in self.regions:
            if base <= addr and addr + size <= base + len(buf):
                return buf, addr - base
        raise ModelError(f"physical address {addr:08x} is outside every region")

    def read(self, addr, size):
        buf, off = self._find(addr, size)
        return int.from_bytes(buf[off:off + size], "big")

    def write(self, addr, size, value):
        buf, off = self._find(addr, size)
        buf[off:off + size] = (value & ((1 << (8 * size)) - 1)).to_bytes(size, "big")

    def load(self, addr, data):
        buf, off = self._find(addr, len(data))
        buf[off:off + len(data)] = data


CCR = 0xFFFFFE92
CCR_CE, CCR_ID, CCR_OD, CCR_TW, CCR_CP = 0x01, 0x02, 0x04, 0x08, 0x10


class Cache:
    """The SH7604 cache (HM section 8): four ways of 64 lines of 16 bytes. Line
    `entry` of way `w` is data[w * 1024 + entry * 16:][:16], which is also its place
    in the data array area (A11-A10 way, A9-A4 entry). Reset clears CCR only."""

    def __init__(self):
        self.ccr = 0
        self.tag = [[0] * 64 for _ in range(4)]
        self.valid = [[False] * 64 for _ in range(4)]
        self.lru = [0] * 64
        self.data = bytearray(4096)

    @property
    def enabled(self):
        return bool(self.ccr & CCR_CE)

    def write_ccr(self, value):
        if value & CCR_CP:                   # every valid bit and LRU (HM 8.4.6)
            self.valid = [[False] * 64 for _ in range(4)]
            self.lru = [0] * 64
        self.ccr = value & 0xCF

    @staticmethod
    def _split(addr):
        return (addr >> 4) & 63, (addr >> 10) & 0x7FFFF

    def _hit(self, addr):
        entry, tag = self._split(addr)
        for w in range(4):
            if self.valid[w][entry] and self.tag[w][entry] == tag:
                return w
        return None

    def _use(self, entry, w):
        """HM table 8.3."""
        set_bits, clear_bits = {0: (0, 0b111000), 1: (0b100000, 0b000110),
                                2: (0b010100, 0b000001), 3: (0b001011, 0)}[w]
        self.lru[entry] = (self.lru[entry] & ~clear_bits) | set_bits

    def _victim(self, entry):
        """HM table 8.4; VERIFY I (two-way mode) and J (no row matches: way 3)."""
        lru = self.lru[entry]
        b = [(lru >> i) & 1 for i in range(6)]
        if self.ccr & CCR_TW:
            return 2 if b[0] else 3
        if b[5] and b[4] and b[3]:
            return 0
        if not b[5] and b[2] and b[1]:
            return 1
        if not b[4] and not b[2] and b[0]:
            return 2
        return 3

    def read(self, mem, addr, size, fetch):
        """A read in the cache area with CE = 1."""
        p = addr & 0x07FFFFFF
        entry, tag = self._split(addr)
        w = self._hit(addr)
        if w is None:
            if self.ccr & (CCR_ID if fetch else CCR_OD):
                return mem.read(p, size)     # no replacement: just the access
            w = self._victim(entry)
            base = w * 1024 + entry * 16
            self.data[base:base + 16] = mem.read(p & ~15, 16).to_bytes(16, "big")
            self.tag[w][entry] = tag
            self.valid[w][entry] = True
        self._use(entry, w)
        off = w * 1024 + entry * 16 + (addr & 15)
        return int.from_bytes(self.data[off:off + size], "big")

    def write(self, addr, size, value):
        """A write in the cache area with CE = 1, after memory: a hit takes it too."""
        w = self._hit(addr)
        if w is not None:
            entry, _ = self._split(addr)
            off = w * 1024 + entry * 16 + (addr & 15)
            self.data[off:off + size] = (value & ((1 << (8 * size)) - 1)).to_bytes(size, "big")
            self._use(entry, w)

    def area_read(self, addr, size):
        """A read of the purge (2), address array (3) or data array (6) area."""
        area = addr >> 29
        if area == 6:
            off = addr & 0xFFF               # VERIFY L: A28-A12 ignored
            return int.from_bytes(self.data[off:off + size], "big")
        if area == 3:
            if size != 4:
                raise ModelError(f"{size}-byte read of the cache address array at "
                                 f"{addr:08x}: longwords only (HM 8.4.9)")
            entry, _ = self._split(addr)
            w = self.ccr >> 6
            return ((self.tag[w][entry] << 10) | (self.lru[entry] << 4)
                    | (int(self.valid[w][entry]) << 2))
        return 0                             # VERIFY L: the purge area reads 0

    def area_write(self, addr, size, value):
        area = addr >> 29
        entry, tag = self._split(addr)
        if area == 6:
            off = addr & 0xFFF
            self.data[off:off + size] = (value & ((1 << (8 * size)) - 1)).to_bytes(size, "big")
        elif area == 3:
            if size != 4:
                raise ModelError(f"{size}-byte write of the cache address array at "
                                 f"{addr:08x}: longwords only (HM 8.4.9)")
            w = self.ccr >> 6
            self.tag[w][entry] = tag
            self.valid[w][entry] = bool(addr & 4)
            self.lru[entry] = (value >> 4) & 63
        else:                                # associative purge (HM 8.4.7)
            w = self._hit(addr)
            if w is not None:
                self.valid[w][entry] = False


# ---------------------------------------------------------------------------------------
# Instructions. Each handler takes (cpu, op). n = op[11:8], m = op[7:4].
# ---------------------------------------------------------------------------------------

def _n(op):
    return (op >> 8) & 15


def _m(op):
    return (op >> 4) & 15


SIZE_BITS = {1: 8, 2: 16, 4: 32}


def _load(size):
    def fn(c, op):            # MOV.x @Rm,Rn
        c.setr(_n(op), sx(c.rd(c.r[_m(op)], size), SIZE_BITS[size]))
    return fn


def _store(size):
    def fn(c, op):            # MOV.x Rm,@Rn
        c.wr(c.r[_n(op)], size, c.r[_m(op)])
    return fn


def _store_predec(size):
    def fn(c, op):            # MOV.x Rm,@-Rn: stores Rm as it was, also when n == m
        n = _n(op)
        addr = (c.r[n] - size) & M32
        c.wr(addr, size, c.r[_m(op)])
        c.setr(n, addr)
    return fn


def _load_postinc(size):
    def fn(c, op):            # MOV.x @Rm+,Rn: Rn gets the data when n == m
        n, m = _n(op), _m(op)
        addr = c.r[m]
        value = sx(c.rd(addr, size), SIZE_BITS[size])
        c.setr(n, value)
        if n != m:
            c.setr(m, addr + size)
    return fn


def _store_r0idx(size):
    def fn(c, op):            # MOV.x Rm,@(R0,Rn)
        c.wr(c.r[_n(op)] + c.r[0], size, c.r[_m(op)])
    return fn


def _load_r0idx(size):
    def fn(c, op):            # MOV.x @(R0,Rm),Rn
        c.setr(_n(op), sx(c.rd(c.r[_m(op)] + c.r[0], size), SIZE_BITS[size]))
    return fn


def _store_gbr(size):
    def fn(c, op):            # MOV.x R0,@(disp,GBR)
        c.wr(c.gbr + (op & 0xFF) * size, size, c.r[0])
    return fn


def _load_gbr(size):
    def fn(c, op):            # MOV.x @(disp,GBR),R0
        c.setr(0, sx(c.rd(c.gbr + (op & 0xFF) * size, size), SIZE_BITS[size]))
    return fn


def op_mov(c, op):
    c.setr(_n(op), c.r[_m(op)])


def op_mov_imm(c, op):
    c.setr(_n(op), sx(op, 8))


def op_movw_pc(c, op):        # PC = c.pc_rel: instruction + 4, or target + 2 in a slot
    c.setr(_n(op), sx(c.rd(c.pc_rel + (op & 0xFF) * 2, 2, pcrel=True), 16))


def op_movl_pc(c, op):
    c.setr(_n(op), c.rd((c.pc_rel & ~3) + (op & 0xFF) * 4, 4, pcrel=True))


def op_mova(c, op):
    c.setr(0, (c.pc_rel & ~3) + (op & 0xFF) * 4)


def op_movl_st_disp(c, op):   # MOV.L Rm,@(disp,Rn)
    c.wr(c.r[_n(op)] + (op & 15) * 4, 4, c.r[_m(op)])


def op_movb_st_disp(c, op):   # MOV.B R0,@(disp,Rn)
    c.wr(c.r[_m(op)] + (op & 15), 1, c.r[0])


def op_movw_st_disp(c, op):   # MOV.W R0,@(disp,Rn)
    c.wr(c.r[_m(op)] + (op & 15) * 2, 2, c.r[0])


def op_movl_ld_disp(c, op):   # MOV.L @(disp,Rm),Rn
    c.setr(_n(op), c.rd(c.r[_m(op)] + (op & 15) * 4, 4))


def op_movb_ld_disp(c, op):   # MOV.B @(disp,Rm),R0
    c.setr(0, sx(c.rd(c.r[_m(op)] + (op & 15), 1), 8))


def op_movw_ld_disp(c, op):   # MOV.W @(disp,Rm),R0
    c.setr(0, sx(c.rd(c.r[_m(op)] + (op & 15) * 2, 2), 16))


def op_movt(c, op):
    c.setr(_n(op), c.t)


def op_swapb(c, op):
    v = c.r[_m(op)]
    c.setr(_n(op), (v & 0xFFFF0000) | ((v & 0xFF) << 8) | ((v >> 8) & 0xFF))


def op_swapw(c, op):
    v = c.r[_m(op)]
    c.setr(_n(op), ((v << 16) | (v >> 16)) & M32)


def op_xtrct(c, op):
    n = _n(op)
    c.setr(n, ((c.r[_m(op)] << 16) | (c.r[n] >> 16)) & M32)


# Arithmetic

def op_add(c, op):
    n = _n(op)
    c.setr(n, c.r[n] + c.r[_m(op)])


def op_add_imm(c, op):
    n = _n(op)
    c.setr(n, c.r[n] + sx(op, 8))


def op_addc(c, op):
    n = _n(op)
    s = c.r[n] + c.r[_m(op)] + c.t
    c.setr(n, s)
    c.sett(s >> 32)


def op_addv(c, op):
    n = _n(op)
    s = sx(c.r[n], 32) + sx(c.r[_m(op)], 32)
    c.setr(n, s)
    c.sett(not -0x80000000 <= s <= 0x7FFFFFFF)


def op_sub(c, op):
    n = _n(op)
    c.setr(n, c.r[n] - c.r[_m(op)])


def op_subc(c, op):
    n = _n(op)
    d = c.r[n] - c.r[_m(op)] - c.t
    c.setr(n, d)
    c.sett(d < 0)


def op_subv(c, op):
    n = _n(op)
    d = sx(c.r[n], 32) - sx(c.r[_m(op)], 32)
    c.setr(n, d)
    c.sett(not -0x80000000 <= d <= 0x7FFFFFFF)


def op_neg(c, op):
    c.setr(_n(op), -c.r[_m(op)])


def op_negc(c, op):
    d = -c.r[_m(op)] - c.t
    c.setr(_n(op), d)
    c.sett(d < 0)


def op_dt(c, op):
    n = _n(op)
    c.setr(n, c.r[n] - 1)
    c.sett(c.r[n] == 0)


def _cmp(test):
    def fn(c, op):
        c.sett(test(c.r[_n(op)], c.r[_m(op)]))
    return fn


op_cmp_eq = _cmp(lambda n, m: n == m)
op_cmp_hs = _cmp(lambda n, m: n >= m)
op_cmp_ge = _cmp(lambda n, m: sx(n, 32) >= sx(m, 32))
op_cmp_hi = _cmp(lambda n, m: n > m)
op_cmp_gt = _cmp(lambda n, m: sx(n, 32) > sx(m, 32))


def op_cmp_str(c, op):
    x = c.r[_n(op)] ^ c.r[_m(op)]
    c.sett(any(((x >> s) & 0xFF) == 0 for s in (0, 8, 16, 24)))


def op_cmp_pz(c, op):
    c.sett(sx(c.r[_n(op)], 32) >= 0)


def op_cmp_pl(c, op):
    c.sett(sx(c.r[_n(op)], 32) > 0)


def op_cmp_eq_imm(c, op):
    c.sett(c.r[0] == (sx(op, 8) & M32))


def op_exts_b(c, op):
    c.setr(_n(op), sx(c.r[_m(op)], 8))


def op_exts_w(c, op):
    c.setr(_n(op), sx(c.r[_m(op)], 16))


def op_extu_b(c, op):
    c.setr(_n(op), c.r[_m(op)] & 0xFF)


def op_extu_w(c, op):
    c.setr(_n(op), c.r[_m(op)] & 0xFFFF)


# Division step (manual's DIV1 pseudocode, unsigned 32-bit compares)

def op_div0s(c, op):
    q = c.r[_n(op)] >> 31
    m = c.r[_m(op)] >> 31
    c.setsr((c.sr & ~(SR_Q | SR_M | SR_T)) | (q << 8) | (m << 9) | (q ^ m))


def op_div0u(c, op):
    c.setsr(c.sr & ~(SR_Q | SR_M | SR_T))


def op_div1(c, op):
    n = _n(op)
    old_q = (c.sr >> 8) & 1
    mbit = (c.sr >> 9) & 1
    rn = c.r[n]
    q = rn >> 31
    divisor = c.r[_m(op)]
    rn = ((rn << 1) | c.t) & M32
    tmp0 = rn
    if old_q == mbit:
        rn = (rn - divisor) & M32
        tmp1 = rn > tmp0
    else:
        rn = (rn + divisor) & M32
        tmp1 = rn < tmp0
    if old_q == 0:
        if mbit == 0:
            q = tmp1 if q == 0 else (not tmp1)
        else:
            q = (not tmp1) if q == 0 else tmp1
    else:
        if mbit == 0:
            q = tmp1 if q == 0 else (not tmp1)
        else:
            q = (not tmp1) if q == 0 else tmp1
    q = int(bool(q))
    c.setr(n, rn)
    c.setsr((c.sr & ~(SR_Q | SR_T)) | (q << 8) | int(q == mbit))


# Multiply and multiply-accumulate

def op_mul_l(c, op):
    c.setctl("macl", c.r[_n(op)] * c.r[_m(op)])


def op_muls_w(c, op):
    c.setctl("macl", sx(c.r[_n(op)], 16) * sx(c.r[_m(op)], 16))


def op_mulu_w(c, op):
    c.setctl("macl", (c.r[_n(op)] & 0xFFFF) * (c.r[_m(op)] & 0xFFFF))


def _set_mac64(c, value):
    value &= M64
    c.setctl("mach", value >> 32)
    c.setctl("macl", value)


def op_dmuls(c, op):
    _set_mac64(c, sx(c.r[_n(op)], 32) * sx(c.r[_m(op)], 32))


def op_dmulu(c, op):
    _set_mac64(c, c.r[_n(op)] * c.r[_m(op)])


def _mac_operands(c, op, size):
    """Read @Rn+ then @Rm+ (Rn first), as the manual's pseudocode."""
    n, m = _n(op), _m(op)
    a = sx(c.rd(c.r[n], size), 8 * size)
    c.setr(n, c.r[n] + size)
    b = sx(c.rd(c.r[m], size), 8 * size)
    c.setr(m, c.r[m] + size)
    return a * b


def _sh1_mach(c, value):
    """The SH-1's MACH keeps bits 9-0 and copies bit 9 into bits 31-10 (PM 6.28, 6.31)."""
    value &= 0x3FF
    return value | 0xFFFFFC00 if value & 0x200 else value


def op_mac_w(c, op):
    prod = _mac_operands(c, op, 2)
    if c.sr & SR_S:
        s = sx(c.macl, 32) + prod
        c.setctl("macl", min(max(s, -0x80000000), 0x7FFFFFFF))
        if c.sh1 and not -0x80000000 <= s <= 0x7FFFFFFF:
            c.setctl("mach", c.mach | 1)     # VERIFY A: SH-1 only, per the pseudocode
    else:
        total = (sx((c.mach << 32) | c.macl, 64) + prod) & M64
        mach = total >> 32
        if c.sh1:
            mach = _sh1_mach(c, mach)
        c.setctl("mach", mach)
        c.setctl("macl", total)


def op_mac_l(c, op):
    prod = _mac_operands(c, op, 4)
    if c.sr & SR_S:           # VERIFY B: the text's signed 48-bit saturation
        mac = sx(((c.mach & 0xFFFF) << 32) | c.macl, 48)
        s = min(max(mac + prod, -(1 << 47)), (1 << 47) - 1)
    else:
        s = sx((c.mach << 32) | c.macl, 64) + prod
    _set_mac64(c, s)


# Logic

def _logic(fn):
    def h(c, op):
        n = _n(op)
        c.setr(n, fn(c.r[n], c.r[_m(op)]))
    return h


op_and = _logic(lambda a, b: a & b)
op_or = _logic(lambda a, b: a | b)
op_xor = _logic(lambda a, b: a ^ b)


def op_not(c, op):
    c.setr(_n(op), ~c.r[_m(op)])


def op_tst(c, op):
    c.sett((c.r[_n(op)] & c.r[_m(op)]) == 0)


def _logic_imm(fn):
    def h(c, op):
        c.setr(0, fn(c.r[0], op & 0xFF))
    return h


op_and_imm = _logic_imm(lambda a, b: a & b)
op_or_imm = _logic_imm(lambda a, b: a | b)
op_xor_imm = _logic_imm(lambda a, b: a ^ b)


def op_tst_imm(c, op):
    c.sett((c.r[0] & op & 0xFF) == 0)


def _logic_gbr(fn):
    def h(c, op):             # x.B #imm,@(R0,GBR)
        addr = c.gbr + c.r[0]
        c.wr(addr, 1, fn(c.rd(addr, 1), op & 0xFF))
    return h


op_and_b = _logic_gbr(lambda a, b: a & b)
op_or_b = _logic_gbr(lambda a, b: a | b)
op_xor_b = _logic_gbr(lambda a, b: a ^ b)


def op_tst_b(c, op):
    c.sett((c.rd(c.gbr + c.r[0], 1) & op & 0xFF) == 0)


def op_tas_b(c, op):
    addr = c.r[_n(op)]
    v = c.rd(addr, 1, tas=True)
    c.sett(v == 0)
    c.wr(addr, 1, v | 0x80, tas=True)


# Shifts and rotates

def _shift(fn):
    def h(c, op):
        n = _n(op)
        value, t = fn(c.r[n], c.t)
        c.setr(n, value)
        if t is not None:
            c.sett(t)
    return h


op_shll = _shift(lambda v, t: (v << 1, v >> 31))
op_shlr = _shift(lambda v, t: (v >> 1, v & 1))
op_shar = _shift(lambda v, t: (sx(v, 32) >> 1, v & 1))
op_rotl = _shift(lambda v, t: ((v << 1) | (v >> 31), v >> 31))
op_rotr = _shift(lambda v, t: ((v >> 1) | ((v & 1) << 31), v & 1))
op_rotcl = _shift(lambda v, t: ((v << 1) | t, v >> 31))
op_rotcr = _shift(lambda v, t: ((v >> 1) | (t << 31), v & 1))
def _dshift(signed):
    """SHAD, SHLD Rm,Rn of the SH-3: Rn to the left by Rm & 31, or for a negative Rm to the right by 32 - (Rm & 31)."""
    def h(c, op):
        n, by = _n(op), c.r[_m(op)]
        if not by >> 31:
            c.setr(n, c.r[n] << (by & 31))
        else:
            c.setr(n, (sx(c.r[n], 32) if signed else c.r[n]) >> (32 - (by & 31)))
    return h


op_shad = _dshift(True)
op_shld = _dshift(False)
op_shll2 = _shift(lambda v, t: (v << 2, None))
op_shlr2 = _shift(lambda v, t: (v >> 2, None))
op_shll8 = _shift(lambda v, t: (v << 8, None))
op_shlr8 = _shift(lambda v, t: (v >> 8, None))
op_shll16 = _shift(lambda v, t: (v << 16, None))
op_shlr16 = _shift(lambda v, t: (v >> 16, None))


# Branches

def _disp8(c, op):
    return c.cur_pc + 4 + sx(op, 8) * 2


def _disp12(c, op):
    return c.cur_pc + 4 + sx(op, 12) * 2


def op_bt(c, op):
    if c.t:
        c.next_pc = _disp8(c, op) & M32


def op_bf(c, op):
    if not c.t:
        c.next_pc = _disp8(c, op) & M32


def op_bt_s(c, op):
    if c.t:
        c.delay(_disp8(c, op))


def op_bf_s(c, op):
    if not c.t:
        c.delay(_disp8(c, op))


def op_bra(c, op):
    c.delay(_disp12(c, op))


def op_bsr(c, op):
    c.delay(_disp12(c, op))
    c.setctl("pr", c.cur_pc + 4)


def op_braf(c, op):
    c.delay(c.cur_pc + 4 + c.r[_n(op)])


def op_bsrf(c, op):
    c.delay(c.cur_pc + 4 + c.r[_n(op)])
    c.setctl("pr", c.cur_pc + 4)


def op_jmp(c, op):
    c.delay(c.r[_n(op)])


def op_jsr(c, op):
    c.delay(c.r[_n(op)])
    c.setctl("pr", c.cur_pc + 4)


def op_rts(c, op):
    c.delay(c.pr)


def op_rte(c, op):
    sp = c.r[15]
    target = c.rd(sp, 4)
    sr = c.rd(sp + 4, 4)
    c.delay(target)
    c.setsr(sr)
    c.setr(15, sp + 8)


def op_trapa(c, op):
    raise CpuException(op & 0xFF, c.cur_pc + 2)


# System control

def op_clrt(c, op):
    c.sett(0)


def op_sett(c, op):
    c.sett(1)


def op_clrmac(c, op):
    c.setctl("mach", 0)
    c.setctl("macl", 0)


def op_nop(c, op):
    pass


def op_sleep(c, op):
    c.sleeping = True


def _ldc(name):
    def h(c, op):             # LDC/LDS Rm,<reg>
        value = c.r[_n(op)]
        if name == "mach" and c.sh1:
            value = _sh1_mach(c, value)
        if name == "sr":
            c.setsr(value)
        else:
            c.setctl(name, value)
    return h


def _ldc_l(name):
    def h(c, op):             # LDC.L/LDS.L @Rm+,<reg>
        m = _n(op)
        value = c.rd(c.r[m], 4)
        if name == "mach" and c.sh1:
            value = _sh1_mach(c, value)
        if name == "sr":
            c.setsr(value)
        else:
            c.setctl(name, value)
        c.setr(m, c.r[m] + 4)
    return h


def _stc(name):
    def h(c, op):             # STC/STS <reg>,Rn
        c.setr(_n(op), getattr(c, name))
    return h


def _stc_l(name):
    def h(c, op):             # STC.L/STS.L <reg>,@-Rn
        n = _n(op)
        addr = (c.r[n] - 4) & M32
        c.wr(addr, 4, getattr(c, name))
        c.setr(n, addr)
    return h


# ---------------------------------------------------------------------------------------
# Decode table: (pattern, mnemonic, handler, flags). Pattern letters: n, m = register
# fields, d / i = displacement / immediate bits; the rest are fixed bits.
# Flags: "sh2" = SH-2 only; "sh3" = of the SH-3, with hit_sh2's DSHIFT alone; "br" = changes the PC, slot illegal in a delay slot;
# "noint" = no interrupt is accepted right after it.
# Mnemonics are spelled as sh-elf-objdump prints them, for the selftest.
# ---------------------------------------------------------------------------------------

INSTRUCTIONS = [
    # Data transfer
    ("0110nnnnmmmm0011", "mov", op_mov, ""),
    ("1110nnnniiiiiiii", "mov", op_mov_imm, ""),
    ("1001nnnndddddddd", "mov.w", op_movw_pc, ""),
    ("1101nnnndddddddd", "mov.l", op_movl_pc, ""),
    ("11000111dddddddd", "mova", op_mova, ""),
    ("0110nnnnmmmm0000", "mov.b", _load(1), ""),
    ("0110nnnnmmmm0001", "mov.w", _load(2), ""),
    ("0110nnnnmmmm0010", "mov.l", _load(4), ""),
    ("0010nnnnmmmm0000", "mov.b", _store(1), ""),
    ("0010nnnnmmmm0001", "mov.w", _store(2), ""),
    ("0010nnnnmmmm0010", "mov.l", _store(4), ""),
    ("0010nnnnmmmm0100", "mov.b", _store_predec(1), ""),
    ("0010nnnnmmmm0101", "mov.w", _store_predec(2), ""),
    ("0010nnnnmmmm0110", "mov.l", _store_predec(4), ""),
    ("0110nnnnmmmm0100", "mov.b", _load_postinc(1), ""),
    ("0110nnnnmmmm0101", "mov.w", _load_postinc(2), ""),
    ("0110nnnnmmmm0110", "mov.l", _load_postinc(4), ""),
    ("0001nnnnmmmmdddd", "mov.l", op_movl_st_disp, ""),
    ("10000000nnnndddd", "mov.b", op_movb_st_disp, ""),
    ("10000001nnnndddd", "mov.w", op_movw_st_disp, ""),
    ("0101nnnnmmmmdddd", "mov.l", op_movl_ld_disp, ""),
    ("10000100mmmmdddd", "mov.b", op_movb_ld_disp, ""),
    ("10000101mmmmdddd", "mov.w", op_movw_ld_disp, ""),
    ("0000nnnnmmmm0100", "mov.b", _store_r0idx(1), ""),
    ("0000nnnnmmmm0101", "mov.w", _store_r0idx(2), ""),
    ("0000nnnnmmmm0110", "mov.l", _store_r0idx(4), ""),
    ("0000nnnnmmmm1100", "mov.b", _load_r0idx(1), ""),
    ("0000nnnnmmmm1101", "mov.w", _load_r0idx(2), ""),
    ("0000nnnnmmmm1110", "mov.l", _load_r0idx(4), ""),
    ("11000000dddddddd", "mov.b", _store_gbr(1), ""),
    ("11000001dddddddd", "mov.w", _store_gbr(2), ""),
    ("11000010dddddddd", "mov.l", _store_gbr(4), ""),
    ("11000100dddddddd", "mov.b", _load_gbr(1), ""),
    ("11000101dddddddd", "mov.w", _load_gbr(2), ""),
    ("11000110dddddddd", "mov.l", _load_gbr(4), ""),
    ("0000nnnn00101001", "movt", op_movt, ""),
    ("0110nnnnmmmm1000", "swap.b", op_swapb, ""),
    ("0110nnnnmmmm1001", "swap.w", op_swapw, ""),
    ("0010nnnnmmmm1101", "xtrct", op_xtrct, ""),
    # Arithmetic
    ("0011nnnnmmmm1100", "add", op_add, ""),
    ("0111nnnniiiiiiii", "add", op_add_imm, ""),
    ("0011nnnnmmmm1110", "addc", op_addc, ""),
    ("0011nnnnmmmm1111", "addv", op_addv, ""),
    ("10001000iiiiiiii", "cmp/eq", op_cmp_eq_imm, ""),
    ("0011nnnnmmmm0000", "cmp/eq", op_cmp_eq, ""),
    ("0011nnnnmmmm0010", "cmp/hs", op_cmp_hs, ""),
    ("0011nnnnmmmm0011", "cmp/ge", op_cmp_ge, ""),
    ("0011nnnnmmmm0110", "cmp/hi", op_cmp_hi, ""),
    ("0011nnnnmmmm0111", "cmp/gt", op_cmp_gt, ""),
    ("0100nnnn00010101", "cmp/pl", op_cmp_pl, ""),
    ("0100nnnn00010001", "cmp/pz", op_cmp_pz, ""),
    ("0010nnnnmmmm1100", "cmp/str", op_cmp_str, ""),
    ("0010nnnnmmmm0111", "div0s", op_div0s, ""),
    ("0000000000011001", "div0u", op_div0u, ""),
    ("0011nnnnmmmm0100", "div1", op_div1, ""),
    ("0011nnnnmmmm1101", "dmuls.l", op_dmuls, "sh2"),
    ("0011nnnnmmmm0101", "dmulu.l", op_dmulu, "sh2"),
    ("0100nnnn00010000", "dt", op_dt, "sh2"),
    ("0110nnnnmmmm1110", "exts.b", op_exts_b, ""),
    ("0110nnnnmmmm1111", "exts.w", op_exts_w, ""),
    ("0110nnnnmmmm1100", "extu.b", op_extu_b, ""),
    ("0110nnnnmmmm1101", "extu.w", op_extu_w, ""),
    ("0000nnnnmmmm1111", "mac.l", op_mac_l, "sh2"),
    ("0100nnnnmmmm1111", "mac.w", op_mac_w, ""),
    ("0000nnnnmmmm0111", "mul.l", op_mul_l, "sh2"),
    ("0010nnnnmmmm1111", "muls.w", op_muls_w, ""),
    ("0010nnnnmmmm1110", "mulu.w", op_mulu_w, ""),
    ("0110nnnnmmmm1011", "neg", op_neg, ""),
    ("0110nnnnmmmm1010", "negc", op_negc, ""),
    ("0011nnnnmmmm1000", "sub", op_sub, ""),
    ("0011nnnnmmmm1010", "subc", op_subc, ""),
    ("0011nnnnmmmm1011", "subv", op_subv, ""),
    # Logic
    ("0010nnnnmmmm1001", "and", op_and, ""),
    ("11001001iiiiiiii", "and", op_and_imm, ""),
    ("11001101iiiiiiii", "and.b", op_and_b, ""),
    ("0110nnnnmmmm0111", "not", op_not, ""),
    ("0010nnnnmmmm1011", "or", op_or, ""),
    ("11001011iiiiiiii", "or", op_or_imm, ""),
    ("11001111iiiiiiii", "or.b", op_or_b, ""),
    ("0100nnnn00011011", "tas.b", op_tas_b, ""),
    ("0010nnnnmmmm1000", "tst", op_tst, ""),
    ("11001000iiiiiiii", "tst", op_tst_imm, ""),
    ("11001100iiiiiiii", "tst.b", op_tst_b, ""),
    ("0010nnnnmmmm1010", "xor", op_xor, ""),
    ("11001010iiiiiiii", "xor", op_xor_imm, ""),
    ("11001110iiiiiiii", "xor.b", op_xor_b, ""),
    # Shifts
    ("0100nnnn00000100", "rotl", op_rotl, ""),
    ("0100nnnn00000101", "rotr", op_rotr, ""),
    ("0100nnnn00100100", "rotcl", op_rotcl, ""),
    ("0100nnnn00100101", "rotcr", op_rotcr, ""),
    ("0100nnnn00100000", "shal", op_shll, ""),
    ("0100nnnn00100001", "shar", op_shar, ""),
    ("0100nnnn00000000", "shll", op_shll, ""),
    ("0100nnnn00000001", "shlr", op_shlr, ""),
    ("0100nnnn00001000", "shll2", op_shll2, ""),
    ("0100nnnn00001001", "shlr2", op_shlr2, ""),
    ("0100nnnn00011000", "shll8", op_shll8, ""),
    ("0100nnnn00011001", "shlr8", op_shlr8, ""),
    ("0100nnnn00101000", "shll16", op_shll16, ""),
    ("0100nnnn00101001", "shlr16", op_shlr16, ""),
    ("0100nnnnmmmm1100", "shad", op_shad, "sh3"),
    ("0100nnnnmmmm1101", "shld", op_shld, "sh3"),
    # Branches
    ("10001011dddddddd", "bf", op_bf, "br"),
    ("10001111dddddddd", "bf.s", op_bf_s, "br sh2"),
    ("10001001dddddddd", "bt", op_bt, "br"),
    ("10001101dddddddd", "bt.s", op_bt_s, "br sh2"),
    ("1010dddddddddddd", "bra", op_bra, "br"),
    ("0000nnnn00100011", "braf", op_braf, "br sh2"),
    ("1011dddddddddddd", "bsr", op_bsr, "br"),
    ("0000nnnn00000011", "bsrf", op_bsrf, "br sh2"),
    ("0100nnnn00101011", "jmp", op_jmp, "br"),
    ("0100nnnn00001011", "jsr", op_jsr, "br"),
    ("0000000000001011", "rts", op_rts, "br"),
    # System control
    ("0000000000001000", "clrt", op_clrt, ""),
    ("0000000000101000", "clrmac", op_clrmac, ""),
    ("0100nnnn00001110", "ldc", _ldc("sr"), "noint"),
    ("0100nnnn00011110", "ldc", _ldc("gbr"), "noint"),
    ("0100nnnn00101110", "ldc", _ldc("vbr"), "noint"),
    ("0100nnnn00000111", "ldc.l", _ldc_l("sr"), "noint"),
    ("0100nnnn00010111", "ldc.l", _ldc_l("gbr"), "noint"),
    ("0100nnnn00100111", "ldc.l", _ldc_l("vbr"), "noint"),
    ("0100nnnn00001010", "lds", _ldc("mach"), "noint"),
    ("0100nnnn00011010", "lds", _ldc("macl"), "noint"),
    ("0100nnnn00101010", "lds", _ldc("pr"), "noint"),
    ("0100nnnn00000110", "lds.l", _ldc_l("mach"), "noint"),
    ("0100nnnn00010110", "lds.l", _ldc_l("macl"), "noint"),
    ("0100nnnn00100110", "lds.l", _ldc_l("pr"), "noint"),
    ("0000000000001001", "nop", op_nop, ""),
    ("0000000000101011", "rte", op_rte, "br"),
    ("0000000000011000", "sett", op_sett, ""),
    ("0000000000011011", "sleep", op_sleep, ""),
    ("0000nnnn00000010", "stc", _stc("sr"), "noint"),
    ("0000nnnn00010010", "stc", _stc("gbr"), "noint"),
    ("0000nnnn00100010", "stc", _stc("vbr"), "noint"),
    ("0100nnnn00000011", "stc.l", _stc_l("sr"), "noint"),
    ("0100nnnn00010011", "stc.l", _stc_l("gbr"), "noint"),
    ("0100nnnn00100011", "stc.l", _stc_l("vbr"), "noint"),
    ("0000nnnn00001010", "sts", _stc("mach"), "noint"),
    ("0000nnnn00011010", "sts", _stc("macl"), "noint"),
    ("0000nnnn00101010", "sts", _stc("pr"), "noint"),
    ("0100nnnn00000010", "sts.l", _stc_l("mach"), "noint"),
    ("0100nnnn00010010", "sts.l", _stc_l("macl"), "noint"),
    ("0100nnnn00100010", "sts.l", _stc_l("pr"), "noint"),
    ("11000011iiiiiiii", "trapa", op_trapa, "br"),
]


class Entry:
    __slots__ = ("mnemonic", "fn", "branch", "sh2_only", "noint", "sh3_only")

    def __init__(self, mnemonic, fn, flags):
        self.mnemonic = mnemonic
        self.fn = fn
        self.branch = "br" in flags.split()
        self.sh2_only = "sh2" in flags.split()
        self.noint = "noint" in flags.split()
        self.sh3_only = "sh3" in flags.split()


def build_decode(sh1, dshift=False):
    """A 65536-entry list: the Entry for each opcode, or None for an illegal one."""
    table = [None] * 65536
    for pattern, mnemonic, fn, flags in INSTRUCTIONS:
        assert len(pattern) == 16, pattern
        entry = Entry(mnemonic, fn, flags)
        if (sh1 and entry.sh2_only) or (entry.sh3_only and not dshift):
            continue
        fixed = int("".join(b if b in "01" else "0" for b in pattern), 2)
        free = [15 - i for i, b in enumerate(pattern) if b not in "01"]
        for k in range(1 << len(free)):
            op = fixed
            for j, bit in enumerate(free):
                if (k >> j) & 1:
                    op |= 1 << bit
            if table[op] is not None:
                raise AssertionError(f"opcode {op:04x}: {table[op].mnemonic} and {mnemonic}")
            table[op] = entry
    return table


_DECODE = {}


def decode_table(sh1, dshift=False):
    if (sh1, dshift) not in _DECODE:
        _DECODE[sh1, dshift] = build_decode(sh1, dshift)
    return _DECODE[sh1, dshift]


# ---------------------------------------------------------------------------------------
# The CPU
# ---------------------------------------------------------------------------------------

class SH2:
    def __init__(self, memory, sh1=False, dshift=False):
        self.mem = memory
        self.sh1 = sh1
        self.table = decode_table(sh1, dshift)
        self.r = [0] * 16
        self.sr = 0xF0
        self.gbr = self.vbr = self.mach = self.macl = self.pr = 0
        self.pc = 0
        self.cur_pc = 0
        self.next_pc = 0
        self.delayed = None
        self.pc_rel = 0                  # PC as PC-relative addressing sees it
        self.addr_fault = None           # first data address error of this step
        self.sleeping = False
        self.reset_kind = None           # "power-on" or "manual", set by reset()
        self.steps = 0                   # I records so far
        self.trace = []
        # Interrupts (see the module docstring)
        self.inhibit = False             # the last instruction accepts no interrupt
        self.irl_schedule = {}           # step -> (level, vector): IRL pins from then on
        self.nmi_schedule = set()        # steps at which an NMI edge arrives
        self.nmi_pin_schedule = {}       # step -> NMI pin level (step 0: at reset)
        self.dreq_schedule = {}          # step -> [(channel, DREQ pin level), ...]
        self.nmi_pin = 1
        self.irl = (0, 0)                # current IRL (level, vector)
        self.nmi_pending = False
        self.module_schedule = {}        # step -> [(source, 0|1), ...]
        self.module_req = set()          # module sources requesting now
        self.intc = {name: 0 for name in ONCHIP_REGS}
        self.intc["icr"] = ICR_NMIL
        self.mod = _module_reset()
        self.cache = Cache()             # its arrays survive reset; CCR does not
        self.no_dmac = False             # hit_sh2's DMAC = 0: its registers read 0
        self.dma_ae_owed = 0             # DMA address errors not yet taken (vector 10)
        self.v_replay = None             # the RTL's V records (replay_volatile)
        self.v_pos = 0
        self._pins_done = -1             # schedule applied through this step
        self.replay_interrupts = False
        self.interrupt_points = {}       # step -> [(vector, source, level), ...]
        self.irq_waiting = 0             # boundaries an acceptable interrupt has waited
        self.irq_latency = []
        self.irq_missed = []

    # -- state ---------------------------------------------------------------------
    @property
    def t(self):
        return self.sr & SR_T

    def setr(self, n, value):
        value &= M32
        self.r[n] = value
        self.trace.append(f"R {n} {value:08x} {self.cur_pc:08x}")

    def setsr(self, value):
        self.sr = value & SR_MASK
        self.trace.append(f"R sr {self.sr:08x} {self.cur_pc:08x}")

    def sett(self, bit):
        self.setsr((self.sr & ~SR_T) | int(bool(bit)))

    def setctl(self, name, value):
        value &= M32
        setattr(self, name, value)
        self.trace.append(f"R {name} {value:08x} {self.cur_pc:08x}")

    def delay(self, target):
        self.delayed = target & M32

    # -- memory --------------------------------------------------------------------
    def phys(self, addr):
        area = (addr >> 29) & 7
        if area in (0, 1) or (area == 7 and not self.sh1):
            return addr & 0x07FFFFFF
        raise ModelError(f"address {addr:08x}: area {area} is not modeled"
                         + (" on the SH-1" if self.sh1 else ""))

    def cache_area(self, addr):
        """True for the cache's purge, address array and data array areas."""
        return not self.sh1 and (addr >> 29) in (2, 3, 6)

    def cached(self, addr):
        return not self.sh1 and addr >> 29 == 0 and self.cache.enabled

    @staticmethod
    def onchip(addr):
        return addr >= 0xFFFFFE00

    @staticmethod
    def _size_error(addr, size, what):
        raise ModelError(f"{size}-byte access to {what} at {addr:08x}: not an access "
                         f"size the SH7604 allows")

    def _module_read(self, addr, size):
        """A read of the FRT, WDT, BSC, SBYCR, SCI or UBC: the value, or None if the
        address is none of theirs (HM sections 6, 7.2, 11.2, 12.2, 13.2, 14.2)."""
        m = self.mod
        if 0xFFFFFE10 <= addr <= 0xFFFFFE19:                     # FRT: bytes only
            if size != 1:
                self._size_error(addr, size, "the FRT")
            f = m["frt"]
            ocr = f["ocrb"] if f["tocr"] & 0x10 else f["ocra"]
            if addr == 0xFFFFFE12:
                f["temp"] = f["frc"] & 0xFF
            if addr == 0xFFFFFE18:
                f["temp"] = f["icr"] & 0xFF
            return {0x10: f["tier"] | 0x01, 0x11: f["cclra"], 0x12: f["frc"] >> 8,
                    0x13: f["temp"], 0x14: ocr >> 8, 0x15: ocr & 0xFF, 0x16: f["tcr"],
                    0x17: f["tocr"] | 0xE0, 0x18: f["icr"] >> 8,
                    0x19: f["temp"]}[addr & 0xFF]
        if addr in (0xFFFFFE80, 0xFFFFFE81, 0xFFFFFE83):        # WDT: bytes
            if size != 1:
                self._size_error(addr, size, "the WDT (reads are bytes)")
            w = m["wdt"]
            return {0x80: w["wtcsr"], 0x81: w["wtcnt"], 0x83: w["rstcsr"]}[addr & 0xFF]
        if 0xFFFFFFE0 <= addr <= 0xFFFFFFFB:                     # BSC: 32, or 16 at +2
            name = next(n for n, (a, _, _) in BSC_REGS.items() if a <= addr < a + 4)
            value = m["bsc"][name] & (0x7FFF if name == "bcr1" else 0xFFFF)  # MASTER 0
            if size == 4 and addr % 4 == 0:
                return value
            if size == 2 and addr % 4 == 2:
                return value
            if size == 2 and addr % 4 == 0:
                return 0
            self._size_error(addr, size, "the BSC")
        if addr == 0xFFFFFE91:                                   # SBYCR
            if size != 1:
                self._size_error(addr, size, "SBYCR")
            return m["sbycr"]
        if addr == CCR:
            if size != 1:
                self._size_error(addr, size, "CCR")
            return 0 if self.sh1 else self.cache.ccr
        if 0xFFFFFE00 <= addr <= 0xFFFFFE05:                     # SCI stub: bytes
            if size != 1:
                self._size_error(addr, size, "the SCI")
            return m["sci"].get(addr, 0x84 if addr == 0xFFFFFE04 else 0)
        if 0xFFFFFF40 <= addr <= 0xFFFFFF7B:                     # UBC stub: 16, 32
            return self._ubc(addr, size)
        d = m["dmac"]
        if self.no_dmac and (DMAC_BASE <= addr < DMAC_BASE + 0x20 or addr == DMAOR or addr in DRCR):
            return 0
        if DMAC_BASE <= addr < DMAC_BASE + 0x20 or addr == DMAOR:
            if size != 4:
                self._size_error(addr, size, "the DMAC (longwords)")
            if addr == DMAOR:
                return d["dmaor"]
            c, reg = (addr - DMAC_BASE) >> 4, (addr >> 2) & 3
            return d[("sar", "dar", "tcr", "chcr")[reg]][c]
        if addr in DRCR:
            if size != 1:
                self._size_error(addr, size, "DRCR")
            return d["drcr"][DRCR.index(addr)]
        return None

    def _ubc(self, addr, size, value=None):
        cells = [addr, addr + 2] if size == 4 else [addr]
        if size not in (2, 4) or addr % size or any(
                c not in UBC_CELLS and c not in UBC_EMPTY for c in cells):
            raise ModelError(f"{size}-byte access to the UBC at {addr:08x}: not a "
                             f"register, or not an access size the SH7604 allows")
        ubc = self.mod["ubc"]
        if value is None:
            out = 0
            for c in cells:
                out = (out << 16) | ubc.get(c, 0)
            return out
        for k, c in enumerate(reversed(cells)):
            if c in ubc:
                ubc[c] = (value >> (16 * k)) & 0xFFFF
        return None

    def _module_write(self, addr, size, value):
        """A write to the FRT, WDT, BSC, SBYCR, SCI or UBC; False if the address is
        none of theirs. Flags that clear by reading 1 and then writing 0 (FTCSR,
        WTCSR.OVF, RSTCSR.WOVF, RTCSR.CMF) are not kept: those registers' reads are
        replayed (VOLATILE)."""
        m = self.mod
        if 0xFFFFFE10 <= addr <= 0xFFFFFE19:
            if size != 1:
                self._size_error(addr, size, "the FRT")
            f, reg = m["frt"], addr & 0xFF
            if reg == 0x10:
                f["tier"] = value & 0x8E
            elif reg == 0x11:
                f["cclra"] = value & 1
            elif reg in (0x12, 0x14):
                f["temp"] = value & 0xFF
            elif reg == 0x13:
                f["frc"] = (f["temp"] << 8) | (value & 0xFF)
            elif reg == 0x15:
                f["ocrb" if f["tocr"] & 0x10 else "ocra"] = (f["temp"] << 8) | (value & 0xFF)
            elif reg == 0x16:
                f["tcr"] = value & 0x83
            elif reg == 0x17:
                f["tocr"] = value & 0x13
            return True                                          # ICR: read-only
        if addr in (0xFFFFFE80, 0xFFFFFE82):                     # WDT: keyed words
            if size != 2:
                self._size_error(addr, size, "the WDT (writes are words)")
            w, key, data = m["wdt"], (value >> 8) & 0xFF, value & 0xFF
            if addr == 0xFFFFFE80 and key == 0xA5:
                w["wtcsr"] = (w["wtcsr"] & 0x80) | (data & 0x67) | 0x18
                if not data & 0x20:
                    w["wtcnt"] = 0
            elif addr == 0xFFFFFE80 and key == 0x5A:
                w["wtcnt"] = data
            elif addr == 0xFFFFFE82 and key == 0x5A:
                w["rstcsr"] = (w["rstcsr"] & 0x80) | (data & 0x60) | 0x1F
            return True
        if 0xFFFFFFE0 <= addr <= 0xFFFFFFFB:                     # BSC: keyed longwords
            if size == 4 and addr % 4 == 0 and (value >> 16) == 0xA55A:
                name = next(n for n, (a, _, _) in BSC_REGS.items() if a == addr)
                writable = BSC_REGS[name][1]
                b = m["bsc"]
                b[name] = (b[name] & ~writable) | (value & writable)
            elif size not in (2, 4) or addr % size:
                self._size_error(addr, size, "the BSC")
            return True                                          # anything else: ignored
        if addr == 0xFFFFFE91:
            if size != 1:
                self._size_error(addr, size, "SBYCR")
            m["sbycr"] = value & 0xDF
            return True
        if addr == CCR:
            if size != 1:
                self._size_error(addr, size, "CCR")
            if not self.sh1:
                self.cache.write_ccr(value)
            return True
        if 0xFFFFFE00 <= addr <= 0xFFFFFE05:
            if size != 1:
                self._size_error(addr, size, "the SCI")
            if addr in m["sci"]:
                m["sci"][addr] = value & 0xFF
            return True                                          # SSR, RDR: ignored
        if 0xFFFFFF40 <= addr <= 0xFFFFFF7B:
            self._ubc(addr, size, value & M32)
            return True
        d = m["dmac"]
        if self.no_dmac and (DMAC_BASE <= addr < DMAC_BASE + 0x20 or addr == DMAOR or addr in DRCR):
            return True                                          # ignored
        if DMAC_BASE <= addr < DMAC_BASE + 0x20 or addr == DMAOR:
            if size != 4:
                self._size_error(addr, size, "the DMAC (longwords)")
            if addr == DMAOR:
                old = d["dmaor"]
                ae = old & 4 and (value & 4 or not d["aerd"])
                nmif = old & 2 and (value & 2 or not d["nmird"])
                d["dmaor"] = (value & 9) | (4 if ae else 0) | (2 if nmif else 0)
                d["aerd"] = d["nmird"] = False
            else:
                c, reg = (addr - DMAC_BASE) >> 4, (addr >> 2) & 3
                if reg == 0:
                    d["sar"][c] = value & M32
                elif reg == 1:
                    d["dar"][c] = value & M32
                elif reg == 2:
                    d["tcr"][c] = value & 0xFFFFFF
                else:
                    te = d["chcr"][c] & 2 and (value & 2 or not d["terd"][c])
                    d["chcr"][c] = (value & 0xFFFD) | (2 if te else 0)
                    d["terd"][c] = False
            self._dma_run()
            return True
        if addr in DRCR:
            if size != 1:
                self._size_error(addr, size, "DRCR")
            d["drcr"][DRCR.index(addr)] = value & 3
            return True
        return False

    # -- DMAC ------------------------------------------------------------------------
    def _dma_flags_read(self, addr, value):
        """Remember TE, AE and NMIF read as 1 (they clear when then written 0)."""
        d = self.mod["dmac"]
        if addr == DMAOR:
            d["aerd"] = d["aerd"] or bool(value & 4)
            d["nmird"] = d["nmird"] or bool(value & 2)
        elif addr in (DMAC_BASE + 0x0C, DMAC_BASE + 0x1C):
            c = (addr - DMAC_BASE) >> 4
            d["terd"][c] = d["terd"][c] or bool(value & 2)

    def _dma_enabled(self, c):
        """DE, DME, and not TE, NMIF, AE or single address mode (TA, not built)."""
        d = self.mod["dmac"]
        chcr = d["chcr"][c]
        return bool(chcr & 1 and d["dmaor"] & 1 and not chcr & 2
                    and not d["dmaor"] & 6 and not chcr & 8)

    def _dma_requests(self):
        """The channels that ask for a unit: enabled, and auto request (AR), or DREQ
        (DRCR = 0) at its active level (DS = 0, AL), or an edge (DS = 1) waiting or
        continuing a burst."""
        d = self.mod["dmac"]
        out = []
        for c in range(2):
            chcr = d["chcr"][c]
            if not self._dma_enabled(c):
                d["edge"][c] = d["bedge"][c] = False
                continue
            if chcr & 0x200:
                out.append(c)
            elif d["drcr"][c] == 0:
                if chcr & 0x40:
                    if d["edge"][c] or d["bedge"][c]:
                        out.append(c)
                elif d["pin"][c] == (chcr >> 5) & 1:
                    out.append(c)
        return out

    def _dreq_pin(self, c, level):
        """The DREQ pin of channel c goes to level: the edge AL selects (0 falling,
        1 rising) is a request for an enabled channel in edge mode."""
        d = self.mod["dmac"]
        if self.sh1 or d["pin"][c] == level:
            return
        d["pin"][c] = level
        chcr = d["chcr"][c]
        if chcr & 0x40 and level == (chcr >> 5) & 1 and self._dma_enabled(c):
            d["edge"][c] = True
        self._dma_run()

    @staticmethod
    def dma_fault(addr, size):
        """HM table 4.6 for the DMAC: misaligned, a longword in H'FFFFFE00-FFFFFEFF, a
        byte in H'FFFFFF00-FFFFFFFF."""
        if addr % size:
            return True
        if addr >= 0xFFFFFE00:
            return (size == 4 and addr < 0xFFFFFF00) or (size == 1 and addr >= 0xFFFFFF00)
        return False

    def _dma_access(self, addr, size, value=None):
        """A DMAC read (value None) or write: on chip, or external memory at A26-A0;
        never the cache."""
        if self.onchip(addr):
            if value is None:
                v = self._module_read(addr, size)
                return self._intc_read(addr, size) if v is None else v
            if not self._module_write(addr, size, value):
                self._intc_write(addr, size, value)
            return None
        if value is None:
            return self.mem.read(addr & 0x07FFFFFF, size)
        self.mem.write(addr & 0x07FFFFFF, size, value)
        return None

    def _dma_run(self):
        """Run every enabled channel to its end, one transfer unit at a time, with the
        RTL's choice of channel (HM 9.3.3). The model moves a whole transfer at once: the
        programs read the destination only after TE (a replayed read)."""
        d = self.mod["dmac"]
        if self.sh1 or getattr(self, "_dma_busy", False):
            return
        self._dma_busy = True                 # a unit's own register writes re-enter
        try:
            while True:
                req = self._dma_requests()
                if not req:
                    d["hold"] = None
                    return
                if d["hold"] in req:
                    c = d["hold"]
                elif len(req) == 2:
                    c = d["rr"] if d["dmaor"] & 8 else 0
                else:
                    c = req[0]
                self._dma_unit(c)
        finally:
            self._dma_busy = False

    def _dma_unit(self, c):
        d = self.mod["dmac"]
        chcr = d["chcr"][c]
        ts, sm, dm = (chcr >> 10) & 3, (chcr >> 12) & 3, (chcr >> 14) & 3
        size = 4 if ts == 3 else 1 << ts
        n = 16 if ts == 3 else size
        tcr = d["tcr"][c]
        nwr = 1 if ts != 3 else (4 if tcr == 0 or tcr >= 4 else tcr)
        sar, dar = d["sar"][c], d["dar"][c]
        if chcr & 0x40 and not chcr & 0x200:  # an edge starts the unit (and a burst)
            d["edge"][c] = False
            if chcr & 0x10:
                d["bedge"][c] = True
        aerr = False
        data = []
        for i in range(4 if ts == 3 else 1):
            a = (sar + 4 * i) & M32 if ts == 3 else sar
            if self.dma_fault(a, size):
                aerr = True
                data.append(0)
            else:
                data.append(self._dma_access(a, size))
        for i in range(nwr):
            # VERIFY O: a 16-byte unit writes DAR + 0, 4, 8, 12 unless DM is fixed
            a = (dar + 4 * i) & M32 if ts == 3 and dm != 0 else dar
            if self.dma_fault(a, size):
                aerr = True
                continue
            self._dma_access(a, size, data[i])
            self.trace.append(f"D {c} {a:08x} {size} {data[i]:08x}")
        if ts == 3:
            d["sar"][c] = (sar + 16) & M32
        elif sm in (1, 2):
            d["sar"][c] = (sar + (n if sm == 1 else -n)) & M32
        if dm in (1, 2):
            d["dar"][c] = (dar + (n if dm == 1 else -n)) & M32
        d["tcr"][c] = (tcr - (nwr if ts == 3 else 1)) & 0xFFFFFF
        if d["tcr"][c] == 0:
            d["chcr"][c] |= 2
            d["bedge"][c] = False
        if aerr:
            d["dmaor"] |= 4
            self.dma_ae_owed += 1
        d["rr"] = 1 - c
        d["hold"] = c if chcr & 0x10 and d["tcr"][c] else None

    def _onchip_read(self, addr, size):
        """An on-chip register read (not an address error), with its V record."""
        value = self._module_read(addr, size)
        if value is None:
            value = self._intc_read(addr, size)
        volatile = any(a in VOLATILE for a in range(addr, addr + size))
        if self.v_replay is not None:
            if self.v_pos >= len(self.v_replay):
                raise ModelError(f"on-chip read at {addr:08x}: the RTL trace has no V "
                                 f"record left for it")
            v_addr, v_size, v_value = self.v_replay[self.v_pos]
            self.v_pos += 1
            if (v_addr, v_size) != (addr, size):
                raise ModelError(f"on-chip read #{self.v_pos - 1}: the model reads "
                                 f"{size} bytes at {addr:08x}, the RTL {v_size} at "
                                 f"{v_addr:08x}")
            if volatile:
                value = v_value
        self._dma_flags_read(addr, value)
        self.trace.append(f"V {addr:08x} {size} {value:08x} {self.cur_pc:08x}")
        return value

    def _intc_reg(self, addr, size):
        """(name, byte offset into the register) for an on-chip access, or an error."""
        for name, (base, width, sizes, _) in ONCHIP_REGS.items():
            if base <= addr < base + width:
                if size not in sizes or addr + size > base + width:
                    raise ModelError(f"{size}-byte access to {name.upper()} at {addr:08x}: "
                                     f"not an access size the SH7604 allows")
                return name, addr - base
        raise ModelError(f"on-chip register {addr:08x}: not modeled (Gate 2 models the INTC, "
                         f"DIVU, FRT, WDT, BSC, SBYCR, DMAC, and UBC and SCI stubs so far)")

    def _intc_read(self, addr, size):
        name, off = self._intc_reg(addr, size)
        width = ONCHIP_REGS[name][1]
        if name == "dvdnt":
            name = "dvdntl"
        shift = 8 * (width - size - off)
        return (self.intc[name] >> shift) & ((1 << (8 * size)) - 1)

    def _intc_write(self, addr, size, value):
        name, off = self._intc_reg(addr, size)
        width, writable = ONCHIP_REGS[name][1], ONCHIP_REGS[name][3]
        shift = 8 * (width - size - off)
        lanes = (((1 << (8 * size)) - 1) << shift) & writable
        if name == "dvdnt":                   # 32/32: the dividend sign-extended, start
            value &= M32
            self.intc["dvdntl"] = value
            self.intc["dvdnth"] = M32 if value >> 31 else 0
            self.divide()
            return
        self.intc[name] = (self.intc[name] & ~lanes) | ((value << shift) & lanes)
        if name == "dvdntl":                  # 64/32: start
            self.divide()

    def divide(self):
        """The DIVU's signed division of DVDNTH:DVDNTL by DVSR (HM 10.3): the quotient,
        truncated toward 0, to DVDNTL, the remainder (the dividend's sign) to DVDNTH. A
        zero divisor or a quotient outside signed 32 bits sets DVCR.OVF; the dividend
        stays (VERIFY D), but with OVFIE = 0 DVDNTL takes H'7FFFFFFF or H'80000000 by
        the quotient's sign, the dividend's for a zero divisor (VERIFY F). The DIVU
        takes 39 clocks; that is the RTL's concern (accesses wait), not the model's."""
        r = self.intc
        n = sx((r["dvdnth"] << 32) | r["dvdntl"], 64)
        d = sx(r["dvsr"], 32)
        if d:
            q = abs(n) // abs(d)
            q = -q if (n < 0) != (d < 0) else q
            rem = n - q * d
        if d == 0 or not -0x80000000 <= q <= 0x7FFFFFFF:
            r["dvcr"] |= DVCR_OVF
            if not r["dvcr"] & DVCR_OVFIE:
                neg = (n < 0) != (d < 0)
                r["dvdntl"] = 0x80000000 if neg else 0x7FFFFFFF
            return
        r["dvdntl"] = q & M32
        r["dvdnth"] = rem & M32

    def modelled_requests(self):
        """The module requests the model computes: DIVU OVFI = DVCR.OVF and OVFIE."""
        req = set()
        if self.intc["dvcr"] & DVCR_OVF and self.intc["dvcr"] & DVCR_OVFIE:
            req.add("divu")
        return req

    def access_fault(self, addr, size, tas=False, pcrel=False):
        """True if a data access is an address error (HM table 4.6): misaligned; a
        longword in on-chip H'FFFFFE00-FFFFFEFF; a byte in H'FFFFFF00-FFFFFFFF; TAS.B
        to the on-chip area; on the SH-2, PC-relative to the purge or address array
        area, and TAS.B to those or the data array area."""
        if addr % size:
            return True
        if addr >= 0xFFFFFE00:
            return tas or (size == 4 and addr < 0xFFFFFF00) or (size == 1 and addr >= 0xFFFFFF00)
        if not self.sh1:
            area = addr >> 29
            return (pcrel and area in (2, 3)) or (tas and area in (2, 3, 6))
        return False

    def rd(self, addr, size, tas=False, pcrel=False):
        addr &= M32
        if self.access_fault(addr, size, tas, pcrel):
            self.addr_fault = self.addr_fault if self.addr_fault is not None else addr
            return 0                         # VERIFY C: undefined data
        if self.onchip(addr):
            return self._onchip_read(addr, size)
        if self.cache_area(addr):
            return self.cache.area_read(addr, size)
        if self.cached(addr) and not tas:    # TAS.B reads past the cache (HM 8.4.4)
            return self.cache.read(self.mem, addr, size, fetch=False)
        return self.mem.read(self.phys(addr), size)

    def wr(self, addr, size, value, tas=False):
        addr &= M32
        if self.access_fault(addr, size, tas):
            self.addr_fault = self.addr_fault if self.addr_fault is not None else addr
            return                           # VERIFY C: no store
        if self.onchip(addr):                # inside the CPU: no bus store
            if not self._module_write(addr, size, value):
                self._intc_write(addr, size, value)
            return
        if self.cache_area(addr):            # inside the CPU too
            self.cache.area_write(addr, size, value)
            return
        p = self.phys(addr)
        self.mem.write(p, size, value)
        if self.cached(addr):
            self.cache.write(addr, size, value)
        shift = 8 * (4 - size - (p & 3))
        be = ((1 << size) - 1) << (shift // 8)
        data = (value & ((1 << (8 * size)) - 1)) << shift
        self.trace.append(f"S {p & ~3:08x} {be:x} {data:08x} {self.cur_pc:08x}")

    def fetch(self, pc):
        if pc & 1 or self.onchip(pc):
            raise AddressError(pc)
        return self.ifetch(pc)

    def ifetch(self, pc):
        """An instruction word, through the cache as a fetch."""
        if self.cache_area(pc):
            return self.cache.area_read(pc, 2)
        if self.cached(pc):
            return self.cache.read(self.mem, pc, 2, fetch=True)
        return self.mem.read(self.phys(pc), 2)

    # -- reset, exceptions, stepping -----------------------------------------------
    def reset(self):
        """Power-on reset, or a manual reset if the NMI pin is low as reset ends:
        PC and SP from vectors 2 and 3 instead of 0 and 1 (HM 4.2, tables 4.2, 4.5)."""
        self.nmi_pin = self.nmi_pin_schedule.get(0, 1)
        self.reset_kind = "power-on" if self.nmi_pin else "manual"
        base = 0 if self.nmi_pin else 8
        self.pc = self.mem.read(self.phys(base), 4)
        self.r[15] = self.mem.read(self.phys(base + 4), 4)
        self.sr = 0xF0
        self.vbr = 0
        self.intc = {name: 0 for name in ONCHIP_REGS}
        self.intc["icr"] = ICR_NMIL if self.nmi_pin else 0
        self.mod = _module_reset()
        self.cache.ccr = 0
        self.dma_ae_owed = 0

    def exception(self, vector, saved_pc, tag=None):
        saved_sr = self.sr
        self.trace.append(f"X {vector} {saved_pc:08x} {saved_sr:08x}" + (f" {tag}" if tag else ""))
        sp = self.r[15]
        if sp & 3 or self.vbr & 3:
            # HM 4.8.3: an address error while stacking; not modeled
            raise ModelError(f"exception {vector} with R15 = {sp:08x}, VBR = {self.vbr:08x}: "
                             f"not a multiple of 4")
        self.wr(sp - 4, 4, saved_sr)
        self.wr(sp - 8, 4, saved_pc)
        self.setr(15, sp - 8)
        self.pc = self.rd(self.vbr + 4 * vector, 4)

    def _emit_i(self, pc, word):
        self.trace.append(f"I {pc:08x} {word}")
        self.steps += 1

    def _execute(self, pc, op, pc_rel=None):
        self._emit_i(pc, f"{op:04x}")
        entry = self.table[op]
        if entry is None:
            raise CpuException(VEC_ILLEGAL, pc)
        self.cur_pc = pc
        if pc_rel is None:
            pc_rel = pc + 4
        self.pc_rel = pc_rel & M32
        entry.fn(self, op)
        self.inhibit = entry.noint

    # -- interrupts ------------------------------------------------------------------
    @property
    def has_schedule(self):
        """Any request schedule at all (a pin level at reset is not a request)."""
        return bool(self.irl_schedule or self.nmi_schedule or self.module_schedule
                    or self.nmi_pin_schedule.keys() - {0})

    def scheduled(self, source):
        """True if the schedules describe this source's requests, so replay checks a
        replayed interrupt from it against them: NMI by its edge or pin schedule, IRL
        by its schedule, a module by the module schedule."""
        if source == "nmi":
            return bool(self.nmi_schedule or self.nmi_pin_schedule.keys() - {0})
        if source == "irl":
            return bool(self.irl_schedule)
        return source in MODELLED_SOURCES or bool(self.module_schedule)

    def _pins(self, upto=None):
        """Apply the request schedule up to this boundary (or through step upto): a
        change at a step that is not a boundary (inside a branch and its delay slot)
        applies at the next one."""
        upto = self.steps if upto is None else upto
        if upto <= self._pins_done:
            return
        due = sorted(k for k in self.irl_schedule if self._pins_done < k <= upto)
        if due:
            self.irl = self.irl_schedule[due[-1]]
        if any(self._pins_done < k <= upto for k in self.nmi_schedule):
            self._nmi_request()
        for k in sorted(k for k in self.nmi_pin_schedule   # step 0: reset set it
                        if self._pins_done < k <= upto):
            self._nmi_pin(self.nmi_pin_schedule[k])
        for k in sorted(k for k in self.dreq_schedule if self._pins_done < k <= upto):
            for c, level in self.dreq_schedule[k]:
                self._dreq_pin(c, level)
        for k in sorted(k for k in self.module_schedule if self._pins_done < k <= upto):
            for source, on in self.module_schedule[k]:
                (self.module_req.add if on else self.module_req.discard)(source)
        self._pins_done = upto

    def _next_event(self):
        """While asleep: apply the next scheduled change after those applied so far,
        as if it arrived during sleep. False if the schedule has no more."""
        later = [k for sched in (self.irl_schedule, self.nmi_schedule,
                                 self.nmi_pin_schedule, self.module_schedule,
                                 self.dreq_schedule)
                 for k in sched if k > self._pins_done]
        if not later:
            return False
        self._pins(min(later))
        return True

    def _wake(self):
        """After SLEEP: True if an interrupt wakes the CPU (the next boundary then
        takes it), False if nothing will and the run ends (HM 14.3.2)."""
        self._pins()
        if self.replay_interrupts:
            if self.steps not in self.interrupt_points:
                return False                 # the RTL did not wake here
            if self.has_schedule:
                while not self.pending_interrupt() and self._next_event():
                    pass
        else:
            while not self.pending_interrupt() and not self.dma_ae_owed:
                if not self._next_event():
                    return False
        self.sleeping = False
        return True

    def _nmi_pin(self, level):
        """The NMI pin goes to level: ICR.NMIL follows it, and the edge ICR.NMIE
        selects (0 falling, 1 rising) requests an NMI (HM 5.2.1, 5.3.1)."""
        if level == self.nmi_pin:
            return
        self.nmi_pin = level
        self.intc["icr"] = (self.intc["icr"] & ~ICR_NMIL) | (ICR_NMIL if level else 0)
        if bool(self.intc["icr"] & ICR_NMIE) == bool(level):
            self._nmi_request()

    def _nmi_request(self):
        """An NMI request: pending, and DMAOR.NMIF set (HM 9.2.5), which stops the
        DMAC; the model's transfers are already done."""
        self.nmi_pending = True
        if not self.sh1:
            self.mod["dmac"]["dmaor"] |= 2

    def module_level(self, source):
        ipr, shift = MODULE_SOURCES[source][:2]
        return (self.intc[ipr] >> shift) & 15

    def module_vector(self, source):
        _, _, vcr, shift, mask = MODULE_SOURCES[source]
        return (self.intc[vcr] >> shift) & mask

    def irl_vector(self, level, external):
        """The vector an IRL interrupt uses: the auto vector unless ICR.VECMD = 1."""
        return external if self.intc["icr"] & ICR_VECMD else 64 + level // 2

    def requested_interrupt(self):
        """The interrupt that wins arbitration among the requests, accepted or not:
        (vector, source, level), or None (HM table 5.4)."""
        if self.nmi_pending:
            return (VEC_NMI, "nmi", 15)
        best = None
        level, vector = self.irl
        if level:
            best = (self.irl_vector(level, vector), "irl", level)
        requesting = self.module_req | self.modelled_requests()
        for source in MODULE_SOURCES:                    # default priority order
            if source in requesting:
                lvl = self.module_level(source)
                if lvl and (best is None or lvl > best[2]):
                    best = (self.module_vector(source), source, lvl)
        return best

    def pending_interrupt(self):
        """The interrupt the requests ask for that the CPU would accept now, or None:
        (vector, source, level)."""
        if self.inhibit:
            return None
        best = self.requested_interrupt()
        if best and (best[1] == "nmi" or best[2] > (self.sr >> 4) & 15):
            return best
        return None

    def _take_dmaae(self):
        """A DMA address error (HM 4.6, 9.3.6): vector 10, SR.I unchanged, taken at
        the next boundary not in a delay slot, even after an instruction that accepts
        no interrupt (as the RTL does)."""
        self.dma_ae_owed -= 1
        self.cur_pc = self.pc
        self.exception(VEC_DMA_ADDRESS, self.pc, "dmaae")

    def take_interrupt(self, vector, source, level):
        saved_pc = self.pc
        self.cur_pc = saved_pc
        tag = f"irl{level}" if source == "irl" else source
        self.exception(vector, saved_pc, tag)
        self.setsr((self.sr & ~0xF0) | (level << 4))
        if source == "nmi":
            self.nmi_pending = False

    def _interrupt_boundary(self):
        """At an instruction boundary: take an interrupt if one is due. Returns True if
        one was taken (the caller then returns without executing an instruction)."""
        self._pins()
        pending = self.pending_interrupt()
        if not self.replay_interrupts:
            if self.dma_ae_owed:              # the RTL takes it ahead of interrupts
                self._take_dmaae()
                return True
            if pending:
                self.take_interrupt(*pending)
                return True
            return False
        points = self.interrupt_points.get(self.steps)
        if points:
            vector, source, level = points.pop(0)
            if not points:
                del self.interrupt_points[self.steps]
            if source == "dmaae":
                if not self.dma_ae_owed:
                    raise ModelError(f"the RTL takes a DMA address error before "
                                     f"instruction #{self.steps} ({self.pc:08x}); the "
                                     f"model's DMAC made none")
                self._take_dmaae()
                return True
            name = f"irl{level}" if source == "irl" else source
            where = f"before instruction #{self.steps} ({self.pc:08x})"
            mask = (self.sr >> 4) & 15
            if source in MODULE_SOURCES:
                level = self.module_level(source)
                expected = self.module_vector(source)
            elif source == "irl":
                expected = self.irl_vector(level, vector)
            else:
                expected = VEC_NMI
            if self.inhibit:
                raise ModelError(f"the RTL takes {name} {where}, right after an "
                                 f"instruction that accepts no interrupt")
            if source != "nmi" and level <= mask:
                raise ModelError(f"the RTL takes {name} {where} at level {level}, but "
                                 f"SR.I is {mask}")
            if vector != expected:
                raise ModelError(f"the RTL takes {name} {where} with vector {vector}; "
                                 f"the model's INTC gives {expected}")
            if self.scheduled(source):
                if pending is None or pending[1:] != (source, level):
                    raise ModelError(f"the RTL takes {name} (level {level}) {where}; "
                                     f"the requests give {pending}")
                if vector != pending[0]:
                    raise ModelError(f"the RTL takes {name} {where} with vector "
                                     f"{vector}; the schedule gives {pending[0]}")
                self.irq_latency.append(self.irq_waiting)
                self.irq_waiting = 0
            self.take_interrupt(vector, source, level)
            return True
        if pending:
            self.irq_waiting += 1
        elif self.irq_waiting:
            self.irq_missed.append((self.steps, self.pc, self.irq_waiting))
            self.irq_waiting = 0
        return False

    def step(self):
        """At an instruction boundary: take an interrupt, or execute one instruction
        with its delay slot if it has one."""
        if self._interrupt_boundary():
            return
        pc = self.pc
        self.cur_pc = pc
        self.inhibit = False
        self.next_pc = (pc + 2) & M32
        self.delayed = None
        self.addr_fault = None
        try:
            try:
                op = self.fetch(pc)
            except AddressError:
                self._emit_i(pc, "----")
                raise CpuException(VEC_ADDRESS, pc) from None
            self._execute(pc, op)
            if self.delayed is None:
                self.pc = self.next_pc
                if self.addr_fault is not None:
                    raise CpuException(VEC_ADDRESS, self.pc)
                return
            # A delayed branch: its slot runs before any exception is taken (HM 4.6.1)
            target = self.delayed
            slot = (pc + 2) & M32
            sop = self.ifetch(slot)
            entry = self.table[sop]
            if entry is None or entry.branch:
                self._emit_i(slot, f"{sop:04x}")
                raise CpuException(VEC_SLOT_ILLEGAL, target)
            self.delayed = None
            self._execute(slot, sop, pc_rel=target + 2)
            self.pc = target
            if self.addr_fault is not None:
                raise CpuException(VEC_ADDRESS, target)
        except CpuException as e:
            self.inhibit = False
            self.exception(e.vector, e.saved_pc)

    def run(self, max_steps):
        """Run until SLEEP with nothing to wake it; returns "sleep" or "max_steps"."""
        while self.steps < max_steps:
            self.step()
            if self.sleeping and not self._wake():
                break
        else:
            return "max_steps"
        # The RTL may run past SLEEP, but it cannot take an interrupt before an
        # instruction the model executed without taking it there
        late = sorted(k for k in self.interrupt_points if k < self.steps)
        if late:
            raise ModelError(f"the RTL takes an interrupt before instruction #{late[0]}, "
                             f"which the model never reached as a boundary")
        return "sleep"


# ---------------------------------------------------------------------------------------
# Trace comparison
# ---------------------------------------------------------------------------------------

REG_NAMES = ("sr", "gbr", "vbr", "mach", "macl", "pr")


def disassemble(op):
    """The mnemonic only (enough to place a failure)."""
    if op is None:
        return "(fetch faulted)"
    entry = decode_table(False)[op]
    return entry.mnemonic if entry else "(illegal)"


def read_trace(path):
    """Return the I, R, S, X and V streams of a trace file as lists of tuples."""
    streams = {"I": [], "R": [], "S": [], "X": [], "V": [], "D": []}
    with open(path, encoding="ascii") as handle:
        for number, line in enumerate(handle, 1):
            fields = line.split()
            if not fields or fields[0].startswith("#"):
                continue
            kind = fields[0]
            try:
                if kind == "I":
                    op = None if fields[2].startswith("-") else int(fields[2], 16)
                    streams["I"].append((int(fields[1], 16), op))
                elif kind == "R":
                    reg = fields[1] if fields[1] in REG_NAMES else int(fields[1])
                    pc = int(fields[3], 16) if len(fields) > 3 else None
                    streams["R"].append((reg, int(fields[2], 16), pc))
                elif kind == "S":
                    pc = int(fields[4], 16) if len(fields) > 4 else None
                    streams["S"].append((int(fields[1], 16), int(fields[2], 16),
                                         int(fields[3], 16), pc))
                elif kind == "X":
                    streams["X"].append((int(fields[1]), int(fields[2], 16),
                                         int(fields[3], 16),
                                         fields[4] if len(fields) > 4 else None))
                elif kind == "V":
                    pc = int(fields[4], 16) if len(fields) > 4 else None
                    streams["V"].append((int(fields[1], 16), int(fields[2]),
                                         int(fields[3], 16), pc))
                elif kind == "D":
                    streams["D"].append((int(fields[1]), int(fields[2], 16),
                                         int(fields[3]), int(fields[4], 16)))
                else:
                    raise SystemExit(f"{path}:{number}: unknown trace record {kind!r}")
            except (IndexError, ValueError):
                raise SystemExit(f"{path}:{number}: malformed record: {line.rstrip()}")
    return streams


def parse_source(tag):
    """'irl9' -> ("irl", 9); 'nmi' -> ("nmi", 15); 'frt-ovi' -> ("frt-ovi", None): a
    module's level comes from its IPR field when the interrupt is taken."""
    if tag == "nmi":
        return "nmi", 15
    if tag.startswith("irl") and tag[3:].isdigit() and 1 <= int(tag[3:]) <= 15:
        return "irl", int(tag[3:])
    if tag in MODULE_SOURCES or tag == "dmaae":
        return tag, None
    raise ValueError(f"unknown interrupt source {tag!r}")


def volatile_reads(path):
    """The V records of an RTL trace, in order: [(address, size, value), ...]."""
    return [v[:3] for v in read_trace(path)["V"]]


def interrupt_points(path):
    """{instruction count: [(vector, source, level), ...]} for the interrupt X records
    of a trace (the count is the number of I records before each)."""
    points, count = {}, 0
    with open(path, encoding="ascii") as handle:
        for line in handle:
            fields = line.split()
            if not fields:
                continue
            if fields[0] == "I":
                count += 1
            elif fields[0] == "X" and len(fields) > 4:
                points.setdefault(count, []).append((int(fields[1]), *parse_source(fields[4])))
    return points


def compare_traces(ref_path, rtl_path, context=6):
    """Check the RTL trace against the reference. Returns a list of failure messages.

    The reference stops at SLEEP. The RTL trace may run on past it in the I and R
    streams, so the reference must be a prefix of those; S and X must match exactly.
    """
    ref = read_trace(ref_path)
    rtl = read_trace(rtl_path)
    failures = []

    def describe_i(stream, index):
        lines = []
        for k in range(max(0, index - context), min(len(stream), index + 1)):
            pc, op = stream[k]
            marker = ">>" if k == index else "  "
            word = "----" if op is None else f"{op:04x}"
            lines.append(f"    {marker} #{k:<6d} {pc:08x}: {word}  {disassemble(op)}")
        return "\n".join(lines)

    def source(pc):
        if pc is None:
            return ""
        op = next((o for p, o in ref["I"] if p == pc), None)
        return f" (by {pc:08x}: {disassemble(op)})"

    for k, ref_event in enumerate(ref["I"]):
        if k >= len(rtl["I"]):
            failures.append(f"I stream: RTL stops after {len(rtl['I'])} instructions; "
                            f"the reference executes {len(ref['I'])}")
            break
        rtl_pc, rtl_op = rtl["I"][k]
        if rtl_pc != ref_event[0] or (ref_event[1] is not None and rtl_op != ref_event[1]):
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
            failures.append(f"R stream: write #{k} differs{source(pc)}\n"
                            f"  reference: {reg} = {value:08x}\n"
                            f"  RTL:       {rtl_reg} = {rtl_value:08x}")
            break

    ref_s = [e[:3] for e in ref["S"]]
    rtl_s = [e[:3] for e in rtl["S"]]
    for k in range(max(len(ref_s), len(rtl_s))):
        a = ref_s[k] if k < len(ref_s) else None
        b = rtl_s[k] if k < len(rtl_s) else None
        if a != b:
            fmt = lambda e: "none" if e is None else f"{e[0]:08x} be {e[1]:x} {e[2]:08x}"
            pc = ref["S"][k][3] if a is not None else None
            failures.append(f"S stream: store #{k} differs{source(pc)}\n"
                            f"  reference: {fmt(a)}\n  RTL:       {fmt(b)}")
            break

    for k, a in enumerate(e[:3] for e in ref["V"]):
        b = rtl["V"][k][:3] if k < len(rtl["V"]) else None
        if a != b:
            fmt = lambda e: "none" if e is None else f"{e[1]} bytes at {e[0]:08x}: {e[2]:08x}"
            failures.append(f"V stream: on-chip read #{k} differs{source(ref['V'][k][3])}\n"
                            f"  reference: {fmt(a)}\n  RTL:       {fmt(b)}")
            break

    for ch in range(2):                       # each channel's DMA writes, in order
        ref_d = [d[1:] for d in ref["D"] if d[0] == ch]
        rtl_d = [d[1:] for d in rtl["D"] if d[0] == ch]
        for k in range(max(len(ref_d), len(rtl_d))):
            a = ref_d[k] if k < len(ref_d) else None
            b = rtl_d[k] if k < len(rtl_d) else None
            if a != b:
                fmt = lambda e: "none" if e is None else f"{e[1]} bytes at {e[0]:08x}: {e[2]:08x}"
                failures.append(f"D stream: channel {ch} write #{k} differs\n"
                                f"  reference: {fmt(a)}\n  RTL:       {fmt(b)}")
                break

    if ref["X"] != rtl["X"]:
        k = next((i for i, (a, b) in enumerate(zip(ref["X"], rtl["X"])) if a != b),
                 min(len(ref["X"]), len(rtl["X"])))
        fmt = lambda x: (f"vector {x[0]}, pc {x[1]:08x}, sr {x[2]:08x}"
                         + (f", {x[3]}" if x[3] else ""))
        a = fmt(ref["X"][k]) if k < len(ref["X"]) else "none"
        b = fmt(rtl["X"][k]) if k < len(rtl["X"]) else "none"
        failures.append(f"X stream: exception #{k} differs\n  reference: {a}\n  RTL:       {b}")
    return failures


# ---------------------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------------------

def _int(text):
    return int(text, 0)


def _irl(text):
    step, level, vector = (_int(v) for v in text.split(":"))
    if not 0 <= level <= 15:
        raise argparse.ArgumentTypeError(f"IRL level {level} is not 0-15")
    return step, level, vector


def _module(text):
    step, source, on = text.split(":")
    if source not in MODULE_SOURCES:
        raise argparse.ArgumentTypeError(f"unknown module source {source!r}")
    if on not in ("0", "1"):
        raise argparse.ArgumentTypeError(f"request {on!r} is not 0 or 1")
    return _int(step), source, on == "1"


def _nmi_pin(text):
    step, level = text.split(":")
    if level not in ("0", "1"):
        raise argparse.ArgumentTypeError(f"NMI pin level {level!r} is not 0 or 1")
    return _int(step), int(level)


def _dreq_pin(text):
    channel, step, level = text.split(":")
    if channel not in ("0", "1") or level not in ("0", "1"):
        raise argparse.ArgumentTypeError(f"DREQ {text!r} is not CHANNEL:STEP:0|1")
    return int(channel), _int(step), int(level)


def _region(text):
    base, size = text.split(":")
    return _int(base), _int(size)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="cmd", required=True)
    run = sub.add_parser("run", help="run an image and write its trace")
    run.add_argument("--image", required=True, help="raw big-endian binary")
    run.add_argument("--load", type=_int, default=0, help="physical load address")
    run.add_argument("--region", type=_region, action="append",
                     help="physical memory BASE:SIZE (repeatable; default 0:0x100000)")
    run.add_argument("--trace", required=True, help="trace file to write")
    run.add_argument("--sh1", action="store_true", help="SH-1 instruction set")
    run.add_argument("--dshift", action="store_true", help="hit_sh2's DSHIFT = 1: SHAD and SHLD of the SH-3")
    run.add_argument("--no-dmac", action="store_true", help="hit_sh2's DMAC = 0: no DMA controller")
    run.add_argument("--max-steps", type=int, default=1_000_000)
    run.add_argument("--rtl-trace", help="replay the interrupts this RTL trace takes")
    run.add_argument("--irl", type=_irl, action="append", default=[],
                     help="STEP:LEVEL:VECTOR: the IRL pins from instruction STEP on "
                          "(level 0 = none; repeatable)")
    run.add_argument("--nmi", type=int, action="append", default=[],
                     help="an NMI edge before instruction STEP (repeatable)")
    run.add_argument("--nmi-pin", type=_nmi_pin, action="append", default=[],
                     help="STEP:0|1: the NMI pin level from instruction STEP on; step 0 "
                          "is the level at reset (default high; repeatable)")
    run.add_argument("--dreq-pin", type=_dreq_pin, action="append", default=[],
                     help="CHANNEL:STEP:0|1: a DMAC DREQ pin's level from instruction "
                          "STEP on (default high; repeatable)")
    run.add_argument("--module", type=_module, action="append", default=[],
                     help="STEP:SOURCE:0|1: a module interrupt request from instruction "
                          f"STEP on; SOURCE is one of {', '.join(MODULE_SOURCES)} (repeatable)")
    compare = sub.add_parser("compare", help="compare a reference and an RTL trace")
    compare.add_argument("--ref", required=True)
    compare.add_argument("--rtl", required=True)
    args = parser.parse_args(argv)

    if args.cmd == "compare":
        failures = compare_traces(args.ref, args.rtl)
        for failure in failures:
            print(failure)
        print(f"sh2_ref compare: {'FAIL' if failures else 'PASS'}")
        return 1 if failures else 0

    mem = Memory(args.region or [(0, 0x100000)])
    with open(args.image, "rb") as f:
        mem.load(args.load, f.read())
    cpu = SH2(mem, sh1=args.sh1, dshift=args.dshift)
    cpu.no_dmac = args.no_dmac
    cpu.irl_schedule = {step: (level, vector) for step, level, vector in args.irl}
    cpu.nmi_schedule = set(args.nmi)
    cpu.nmi_pin_schedule = dict(args.nmi_pin)
    for channel, step, level in args.dreq_pin:
        cpu.dreq_schedule.setdefault(step, []).append((channel, level))
    for step, source, on in args.module:
        cpu.module_schedule.setdefault(step, []).append((source, on))
    if args.rtl_trace:
        cpu.replay_interrupts = True
        cpu.interrupt_points = interrupt_points(args.rtl_trace)
        cpu.v_replay = volatile_reads(args.rtl_trace)
    status = "error"
    try:
        cpu.reset()
        status = cpu.run(args.max_steps)
    except ModelError as e:
        print(f"sh2_ref: model error after {cpu.steps} steps: {e}", file=sys.stderr)
    with open(args.trace, "w") as f:
        f.write("\n".join(cpu.trace) + "\n")
    mode = "SH-1" if args.sh1 else "SH-2"
    irq = ""
    if cpu.irq_latency:
        irq = (f" ({len(cpu.irq_latency)} interrupts, up to {max(cpu.irq_latency)} "
               f"instructions late)")
    if cpu.reset_kind == "manual":
        mode += ", manual reset"
    print(f"sh2_ref run ({mode}): {status} after {cpu.steps} steps, pc {cpu.pc:08x}{irq}")
    for steps, pc, waited in cpu.irq_missed:
        print(f"sh2_ref: an interrupt acceptable for {waited} instructions went away "
              f"before instruction #{steps} ({pc:08x}) without the RTL taking it")
    return 0 if status == "sleep" and not cpu.irq_missed else 1


if __name__ == "__main__":
    sys.exit(main())
