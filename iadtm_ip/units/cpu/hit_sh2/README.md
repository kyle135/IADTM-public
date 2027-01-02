# hit_sh2 — Hitachi SH-2 (SH7604)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The SH-2 is Hitachi's 32-bit RISC CPU with 16-bit instructions, delayed branches and a
32 × 32 → 64 multiply-accumulate unit. The SH7604 adds a 4 KB four-way cache (or 2 KB
cache and 2 KB RAM) and on-chip modules: DIVU, FRT, WDT, a two-channel DMAC, INTC, BSC,
SCI and UBC. The Sega Saturn has two, a master and a slave.

## Status

| | |
| --- | --- |
| **Maturity** | Saturn Gate 1 done (2026-12-13): the whole instruction set, delayed branches, exceptions, IRL and NMI interrupts; the five-stage pipeline with the manual's cycle counts. Gate 2 done (2026-12-14, [note](doc/HIT_SH2_GATE2.md)): the interrupt controller, division unit, free-running and watchdog timers, the bus controller's registers, SBYCR with UBC and SCI stubs, the cache and the DMAC are in; fit checkpoint 1: two cores take 21,591 LUTs on the XC7Z020 and meet 57.27 MHz with `i_ce` every other clock. On the ZedBoard (2026-12-14) one core at 57.23 MHz, `i_ce` every other clock, passes eight of the directed programs from block RAM (`make sh2_board_bit` in `consoles/ss`) |
| **Verified** | `make sh2_trace` in [`consoles/ss`](../../consoles/ss/README.md): 318 of 318 programs match the reference interpreter `ss/sw/tools/sh2_ref.py`, trace for trace, 51 of them with the cache on; `make sh2_timing`: 264 of 264 take exactly the states of the pipeline model `ss/sw/tools/sh2_timing.py` (`intc.S`, `divu.S`, `cache.S` and `dmac.S` are left out: on-chip access times, cache misses and DMA cycles are Saturn Gate 13's); `make sh2_trace_fast`: the same with `FAST` = 1, 319 of 319 with `load_mac.S` (2027-01-01); `make sh2_trace_greek`: with `FAST` = 1, `PAIR` = 1 and `DMAC` = 0, as Greek has it, 319 of 319 with `no_dmac.S` in place of `dmac.S` (2027-01-01); `make sh2_trace_ce`: the same 318 with idle clocks between `i_ce` pulses |
| **Used by** | [Sega Saturn](../../consoles/ss/README.md) (`FEAT-082`): the master boots on the `ss` top |
| **Resources** | Out of context on the ZedBoard's XC7Z020 (`make sh2_fit` in `consoles/ss`, Vivado 2024.2): 5,392 LUTs (10%), 1,396 flip-flops, 4 DSPs, no block RAM; Fmax 53.0 MHz. The worst path was MAC's second operand read, multiply and accumulate in one clock (see [the pipeline note](doc/HIT_SH2_PIPELINE.md), step 5); since 2026-12-16 the accumulate comes a clock later (see Multiplier), not yet measured out of context |
| **Next** | Saturn Gate 3 ([plan](../../consoles/ss/doc/SS_GATE3.md)): master and slave on the C-bus, the BIOS starts |

## Files

| File | Module |
| --- | --- |
| `hdl/hit_sh2.sv` | `hit_sh2`, the SH7604: the core and the on-chip modules, on a peripheral bus |
| `hdl/hit_sh2_core.sv` | `hit_sh2_core`, the CPU: the instruction set, the pipeline, exceptions and interrupts |
| `hdl/hit_sh2_intc.sv` | `hit_sh2_intc`, the interrupt controller's registers and on-chip arbitration |
| `hdl/hit_sh2_divu.sv` | `hit_sh2_divu`, the division unit |
| `hdl/hit_sh2_frt.sv` | `hit_sh2_frt`, the free-running timer |
| `hdl/hit_sh2_wdt.sv` | `hit_sh2_wdt`, the watchdog timer |
| `hdl/hit_sh2_bsc.sv` | `hit_sh2_bsc`, the bus state controller's registers and refresh timer |
| `hdl/hit_sh2_stubs.sv` | `hit_sh2_stubs`, SBYCR and the UBC and SCI registers, without function (the SCI's only with `SCI` = 0) |
| `hdl/hit_sh2_sci.sv` | `hit_sh2_sci`, the serial communication interface, built with `SCI` = 1 |
| `hdl/hit_sh2_cache.sv` | `hit_sh2_cache`, the 4 KB cache and CCR, between the core and the pins |
| `hdl/hit_sh2_dmac.sv` | `hit_sh2_dmac`, the two-channel DMA controller |
| `inc/hit_sh2_filelist.mk` | The source list, `HIT_SH2_SOURCES` |
| `Makefile` | `make sh2_lint` (Verilator `-Wall`, this unit alone); `make trace`, `trace_ce`, `timing` and `fit` run the `sh2_` targets of those names in [`consoles/ss`](../../consoles/ss/README.md), where the benches are |

## Parameters

| Parameter | Meaning |
| --- | --- |
| `MASTER` | Reset as master (the MD5 pin): BCR1.MASTER reads 0 when set (`hit_sh2` only) |
| `SCI` | 1: the serial communication interface (`hit_sh2_sci`) with its pins `i_rxd`, `i_sck`, `o_txd`, `o_sck`, `o_sck_oe`, its four interrupts and its DMAC requests. 0 (the default, the Saturn's): only the stub's registers; `o_txd` and `o_sck` read 1, `o_sck_oe` 0. The 32X sets it on both SH-2s and links them |
| `FAST` | 1: load data is never forwarded to the EX of the same clock, and the other forwards come from registers alone, so the cache isn't in EX's paths. All programs give the same results; a MAC right after the load of one of its pointers takes one state more than the manual's. Out of context on the XC7Z020, with two clocks of 100 MHz for each of its own, it meets 50 MHz by 0.549 ns (2027-01-01); without it, in Greek, the longest path took 29.4 ns. 0 (the default, for the Saturn and the 32X): the manual's states. Greek sets it. It also fetches ahead: while neither a load or store nor a fetch uses the cache, the next longword of code goes into a buffer, if the cache has it, so a slot with a load or store needs no extra state for its fetch. A branch and a write to that longword empty it. And it multiplies without the SH7604's waits: MUL.L and DMULx.L take one slot, not two; the product is there for the next instruction, a MAC's sum one state later, where the SH7604 takes two to four; and the slot of an instruction that uses what STS MACH or STS MACL has just read isn't split |
| `DSHIFT` | 1: two instructions of the SH-3 more, SHAD Rm,Rn (`0100nnnnmmmm1100`) and SHLD Rm,Rn (`0100nnnnmmmm1101`), in one slot: Rn to the left by Rm's low five bits, or with a negative Rm to the right by 32 less them (1 to 32), SHAD with the sign and SHLD with zeros; T stays. GCC's `-m3` uses them for every shift by more than a step, and in Charon nothing else that the SH-2 hasn't got. 0 (the default, for the Saturn and the 32X): both are illegal instructions, as on the SH7604. Greek sets it |
| `PAIR` | 1: a cache line comes in two bus reads of 8 bytes, the half with the wanted longword last; `i_bus_rdat` has the longword at `o_bus_adr` and `i_bus_rdat_mate` the other one of its 8 bytes. 0 (the default, for the Saturn and the 32X): four reads of a longword, as the SH7604 makes them; `i_bus_rdat_mate` isn't used. Greek sets it |
| `WBUF` | 1: the SH7604's write buffer (HM 7.11.2): an external write ends at once for the CPU or the DMAC and goes out from a register; the next external access waits for it, an on-chip one or a cache hit doesn't. A program that must know that a write has arrived reads the address back. The Saturn sets it. 0 (the default): every write is waited for |
| `DMAC` | 1 (the default, for the Saturn and the 32X): the DMA controller. 0: none; its registers, but for VCRDMA0/1 in the INTC, read 0 and ignore writes, so a transfer never starts. Greek leaves it out, since none of its programs use it |
| `SH1` | 1: the SH-1 instruction set. DMULS.L, DMULU.L, MUL.L, MAC.L, DT, BF/S, BT/S, BRAF and BSRF raise the illegal instruction exception (slot illegal in a delay slot), and MACH keeps 10 bits as the SH-1's does. For a low-level CD block later (Saturn decision D2) |

## How the core works

**The pipeline.** The core runs the SH-2's five stages, IF, ID, EX, MA and WB, and
advances them together one *slot* at a time, as the Programming Manual's section 7
describes. [`doc/HIT_SH2_PIPELINE.md`](doc/HIT_SH2_PIPELINE.md) has the rules and the
design; in short:

- A slot runs the MA stage's memory or multiplier access, then the bus fetch if the
  slot has one, then in its last clock EX executes, ID issues and every stage moves
  on. An MA and a bus fetch in one slot therefore take MA + IF states, as PM 7.4 says.
- ID issues each instruction as one or more micro-operations, one per slot, and holds
  the next instruction meanwhile. TAS.B, the `#imm,@(R0,GBR)` logic forms, LDC.L,
  STC.L, MAC, MUL.L, DMULx, RTE, TRAPA and the exception and interrupt sequences all
  use the manual's stage lists.
- EX reads registers through a forward of the MA stage's writes in the same clock; the
  load-use split is inserted only for the manual's timing.
- The multiplier computes in the MA that starts it and stays busy for the manual's mm
  states (more on the SH-1); a later multiplier MA waits for it.
- `i_ce` paces the clock; a bus access moves on at `i_bus_ready`. Every register moves
  only on `i_ce` and every input is sampled only on `i_ce`, so `i_clk` may run faster
  than the SH-2 with the core's paths given two clocks (`ss/syn/sh2_fit_mc.xdc`); the
  system holds ready, read data and the vector until an `i_ce` clock takes them.

**Fetch.** A bus fetch reads the whole longword and keeps it, so the second
instruction of an aligned pair is fetched with no bus cycle (the manual's `if`). As on
the SH-2, an instruction already fetched is not fetched again after a store to it. The
fetch goes through the cache (below), flagged as a fetch for CCR.ID.

**Delayed branches.** A delayed branch (BRA, BSR, BRAF, BSRF, JMP, JSR, RTS, RTE, and
BT/S or BF/S when taken) passes its target to the fetch after its slot instruction's
EX; a taken BT or BF discards the two instructions fetched behind it. In a slot:

- A branch, TRAPA or an undefined opcode raises slot illegal (vector 6). It pushes the
  branch's target (SH7604 HM 4.5.3).
- PC-relative addressing (MOV.W/MOV.L `@(disp,PC)`, MOVA) uses the target + 2 as its PC
  (PM 6.33, 6.36).

**Exceptions.**

- **Reset:** PC and SP come from vectors 0 and 1 (power-on), or from vectors 2 and 3
  (H'08, H'0C) when the NMI pin is low as reset ends: a manual reset (HM 4.2). SR.I is
  15 and VBR 0 either way.
- **Illegal instruction** (vector 4): pushes the instruction's own address.
- **TRAPA** pushes the next instruction's address.
- **Data address error** (a word access at an odd address, a longword access not on
  a multiple of 4, or one of the on-chip accesses of HM table 4.6: a longword in
  H'FFFFFE00-FFFFFEFF, a byte in H'FFFFFF00-FFFFFFFF, TAS.B anywhere on chip):
  - The access does not reach the bus. It reads 0, and a write does nothing.
  - The instruction still completes, register updates included, and the exception
    (vector 9) follows it. If the access was in a delayed branch or its slot, the
    exception follows the slot.
  - It pushes the next PC (the branch target after a slot). This is HM 4.3.2 and 4.6.1.
    The faulting data is undefined there, and the choice made here matches `sh2_ref.py`.
- **Fetch address error:** a fetch from an odd PC, or from the on-chip area, raises an
  address error that pushes that PC.
- **Stacking:** every exception pushes SR at R15-4, then PC at R15-8, then reads its
  vector from VBR + 4 × vector.

**Interrupts.** An interrupt is accepted in an instruction's ID, which the exception
sequence replaces (PM 7.7.7). That is never
between a branch and its slot, and never right after LDC, LDS, STC or STS (or their
`.L` forms), as HM table 4.10 requires.

- **NMI** is an edge on `i_nmi`, falling or rising as ICR.NMIE selects. It always wins
  and sets SR.I to 15.
- **IRL** is taken when `i_irl` is above SR.I, and sets SR.I to that level.
  - With ICR.VECMD = 0 (the reset value) the vector is the auto vector, 64 + level / 2.
  - With VECMD = 1, as the Saturn runs, the core raises `o_iack` and waits for the
    system's `i_ivec` (the external vector fetch).
- `o_iack_lvl` gives the level being acknowledged.
- SLEEP waits for an interrupt.

**On-chip registers** (H'FFFFFE00 and up) answer inside the CPU, with no external
bus cycle. The core's MA stage sends them out on a peripheral port with the external
bus's lanes and handshake; each module decodes its own addresses, and one may hold
ready low (the DIVU while it divides). Address errors (HM table 4.6) never reach it.
So far:

- **INTC** (`hit_sh2_intc`): ICR (NMIL reads the NMI pin; NMIE, VECMD), IPRA, IPRB,
  VCRA-VCRD, VCRWDT and VCRDMA0/1 (the DMAC's vectors); reserved bits read 0. It
  picks the requesting module with the highest IPRA/IPRB level (level 0 masks it),
  ties in HM table 5.4's order, and hands it to the core: NMI wins, then IRL or the
  module by level, IRL winning a tie. A module's vector is its VCR field; it never
  makes an external vector fetch. The trace's X record names the source as
  `sh2_ref.py` does (`divu`, `frt-ovi`, ...).
- **DIVU** (`hit_sh2_divu`): 32/32 by a DVDNT write, 64/32 by a DVDNTL write; signed,
  the quotient truncated toward 0 and the remainder with the dividend's sign; overflow
  (a zero divisor, or a quotient outside 32 bits) sets OVF, saturates DVDNTL when
  OVFIE = 0, and with OVFIE requests OVFI. One quotient bit per clock, 39 clocks per
  division and 6 for one that overflows; an access waits for the end, and a read right after a
  write takes a clock more (HM 10.4.1). `ss_divu_tb` (`consoles/ss`) checks these, and the results, with 200,000 divisions. The choices the manual leaves
  open are [the Gate 2 note's VERIFY D-F](doc/HIT_SH2_GATE2.md#decisions-marked-verify).

- **FRT** (`hit_sh2_frt`): FRC at phi/8, /32 or /128 (the external clock never
  counts: FTCI is unconnected on the Saturn), OCRA/OCRB with CCLRA, input capture on
  `i_fti` (the edge TCR.IEDG picks), the 16-bit registers through TEMP (HM 11.3), and
  ICI, OCI and OVI.
- **WDT** (`hit_sh2_wdt`): keyed word writes (H'5A to WTCNT, H'A5 to WTCSR; H'A500
  and H'5A to RSTCSR), byte reads; interval mode's OVF and ITI, watchdog mode's WOVF.
  The WDTOVF pin and internal reset are not modelled.
- **BSC** (`hit_sh2_bsc`): BCR1, BCR2, WCR, MCR written only by a longword with
  H'A55A on top; the refresh timer's RTCNT, RTCOR, CMF and CMI. The registers don't
  change the external bus, whose timing on the Saturn is the system's.
- **Stubs** (`hit_sh2_stubs`): SBYCR, the SCI's registers (SSR always reads H'84,
  the transmitter empty; only with `SCI` = 0) and the UBC's, read and written with no
  function.
- **SCI** (`hit_sh2_sci`, HM section 13, with `SCI` = 1): asynchronous mode (7 or 8
  bits, parity, one or two stops, the multiprocessor bit and MPIE) and clocked
  synchronous mode, on the internal clock or SCK; the baud rate generator (CKS, BRR);
  the error flags of HM tables 13.12 and 13.14; ERI, RXI, TXI and TEI through the
  INTC (IPRB, VCRA, VCRB); RXI and TXI as the DMAC's requests (DRCR RS = 1, 2), whose
  accesses to RDR and TDR clear RDRF and TDRE. The choices the manual leaves open are
  listed as VERIFY in the module's header. Its bench is the 32X's
  [`s32x_sci_tb`](../../consoles/s32x/hvl/s32x_sci_tb.sv), two SCIs wired as the
  32X wires them; the 32X's Gate 5 test runs them in the whole console.

Flags that HM says clear "when read as 1, then written 0" do exactly that: each
remembers being read as 1 until the next write to its register.

- **Cache** (`hit_sh2_cache`, HM section 8): between the core's bus port, which
  carries all 32 address bits, and the pins. Four ways of 64 lines of 16 bytes,
  write-through, with the pseudo-LRU of HM tables 8.3 and 8.4 and CCR at H'FFFFFE92.
  - **Areas** by A31-A29: the cache area (cached when CE = 1), cache-through and I/O
    (straight to the bus), the associative purge, the address array (tag, LRU and
    valid bit of the way CCR.W picks) and the data array (the 4 KB as RAM). The last
    three never reach the bus. A purge takes 2 clocks (HM 8.4.7; `ss_sh2cache_tb`).
  - **A hit** answers in the clock of the request, so the core sees Gate 1's
    one-clock memory. **A miss** fills the line with four longword reads marked
    `o_bus_burst`, the wanted longword last (HM figure 8.4), and hands it to the core
    with the fourth. OD and ID turn off the fill for data and for fetches.
  - **Writes** always go to the bus, and also to a line that hits. TAS.B reads past
    the cache. CP clears every valid bit and LRU at once; reset clears only CCR.
  - **Two-way mode** fills ways 2 and 3 only; ways 0 and 1 are 2 KB of RAM.
  - The SH-1 build has no cache. The choices the manual leaves open are
    [VERIFY I-M](doc/HIT_SH2_GATE2.md#decisions-marked-verify).
- **New address errors** (HM table 4.6) on the SH-2: a PC-relative access to the purge
  or address array area, and TAS.B to those or the data array area.

- **DMAC** (`hit_sh2_dmac`, HM section 9): two channels in dual address mode, with
  SAR, DAR, TCR, CHCR, DMAOR and DRCR on the peripheral bus.
  - **Requests:** auto request, or the new `i_dreq[1:0]` pins by level or edge.
    Single address mode (TA = 1) is not built. RS = 1 and 2 take the SCI's RXI and
    TXI (0 with `SCI` = 0).
  - **Units:** byte, word, longword or 16 bytes, with fixed, incrementing or
    decrementing addresses, in cycle-steal or burst mode.
  - **Priority:** fixed or round robin.
  - **Ending:** TE (with DEI through the INTC); a DE or DME of 0, NMIF (each NMI
    edge) or AE stops the channels after the unit in progress.
  - **Address errors** (a misaligned access; a size HM table 4.6 forbids on chip)
    skip that access, set AE, and make the core take vector 10.
  - **Its accesses** share the pins and the peripheral bus with the CPU through an
    arbiter in `hit_sh2`. They never look in the cache, so a DMA write behind a
    cached line leaves it stale.
  - The choices the manual leaves open are
    [VERIFY N-P](doc/HIT_SH2_GATE2.md#decisions-marked-verify).

**Multiplier.** One signed 33 × 33 multiplier serves MUL.L, MULS.W, MULU.W, DMULS.L,
DMULU.L and both MAC forms; its operands are sign- or zero-extended to suit each one.

- **MAC.W with S = 1** saturates MACL to 32 bits and leaves MACH alone. On the SH-1, an
  overflow also sets MACH bit 0, after MACL, as the reference writes it; a flag tells
  the trace monitor to print MACL first.
- **MAC.L with S = 1** adds the product to MAC's low 48 bits, taken as a signed value,
  and saturates the result to 48 bits.
- **A MAC's accumulate comes one SH-2 clock after its second operand's MA**
  (2026-12-16, Saturn Gate 3 step 4). The MA latches the operand (`r_macb`), the size
  and SR.S; the multiply and accumulate then run from registers and write MACH/MACL on
  the next `i_ce` (`r_macp`). The multiplier's busy count (at least 2 after a MAC)
  holds back every instruction that reads or writes MACH/MACL or uses the multiplier,
  so no program can see the difference, and the cycle counts are unchanged. The trace
  still reports the writes at the MA (a copy only the bench reads, which synthesis
  drops), and a simulation-only check stops the run if the two ever differ. This takes
  the read data's path through the cache and the on-chip bus off the multiplier,
  which was the core's longest path and failed the whole Saturn's ZedBoard timing.

**Register writes and the trace.** The MA stage has two general-register write ports
and one for the control registers, and EX one of each; the core drives them out as
trace events (`w_trm_*`, `w_tre_*`, with `w_tri` for each instruction, `w_trs` for a
store and `w_trx` for an exception). Within a clock the monitor prints MA's writes
before EX's. An instruction's MA is never later than the next one's EX, and its own
writes come in the order `sh2_ref.py` uses (MAC: Rn, Rm, MACH, MACL; LDC.L: SR, then
Rm), so a trace from the RTL lines up with the reference's.

### Not yet

- Single address DMA. The caches in block RAM and a smaller DMAC (fit checkpoint 1's
  savings). MAC's memory operand from a register, for timing margin.
- **Gate 13:** on-chip module access times (the HM's peripheral bus cycles), the
  the cache's timing: a miss's cycles and the fetches the real chip
  makes ahead of the program.
- `MASTER`.

## Verification

The core is checked by trace comparison, as `mips32_1` is for the PS1.
`ss/hvl/ss_sh2_trace_tb.sv` runs a program on `hit_sh2` alone, with 1 MB of memory
and 0-3 random wait states on every bus cycle. `ss/hvl/ss_sh2_trace_monitor.sv` writes
one record for each executed instruction (`I`), register write (`R`), bus store (`S`)
and exception (`X`), and one for each on-chip register read (`V`).
`ss/sw/tools/run_sh2_trace.py` then:

1. runs the program on the RTL;
2. runs it on the reference interpreter `sh2_ref.py`. The reference replays any
   interrupts the RTL took, checking that each was allowed where it happened. It also
   takes the RTL's value for each read of a register that changes with time: the
   timers' counters and flags, which an instruction-level model can't know;
3. compares the two traces stream by stream.

Because those reads are replayed, the timers' own behaviour is checked by the
directed programs' known answers, not by the comparison.

`make sh2_timing` runs the same programs with memory that answers in the clock it is
asked (`+ZERO_WAIT`). The bench then also writes the clock at which each instruction's
EX ends, and the runner compares the states between them with
`ss/sw/tools/sh2_timing.py`. That is a slot-level model of the manual's pipeline,
itself checked (`sh2_timing.py selftest`) against table B.1 and the manual's worked
figures. A program passes model options in a `/* timing-args: ... */` comment line
(`interrupts.S`: `--ext-vector`, the external vector fetch). A program whose timing the
model does not cover says `/* timing: skip <reason> */` and is left out (`intc.S` and
`divu.S`: the DIVU's waits; `cache.S`: its misses; `dmac.S`: the bus cycles DMA
steals).

| Programs | What they cover |
| --- | --- |
| `branch.S` | BT/BF, BT/S and BF/S taken and not, BRA, BSR, BRAF, BSRF, JMP, JSR, RTS, a DT loop, PC-relative addressing in a slot |
| `exceptions.S` | Illegal and slot illegal (a branch, TRAPA, an undefined opcode in a slot), TRAPA, RTE restoring SR, a moved VBR, address errors (odd word read, misaligned longword write and pre-decrement, in a delay slot, odd fetch, MAC.W's second operand) |
| `muldiv.S` | Every multiply, MAC.W/MAC.L with S = 0 and 1 (saturation both ways), 32/16 and 64/32 unsigned and 16/16 signed division by DIV1 |
| `load_mac.S` | A MAC right after the load of either pointer, and the other values that EX takes from the MA in its slot; with `FAST` = 1 it fails if that slot isn't split |
| `no_dmac.S` | Only with `DMAC` = 0 (`make sh2_trace_greek`): the DMA registers read 0 after a write, and a transfer set up to start at once moves nothing |
| `dshift.S` | Only with `DSHIFT` = 1 (`make sh2_trace_greek`, whose random programs have both instructions too): SHAD and SHLD of 8 values by 90 amounts against shifts by one place, T, in a delay slot, right after the load of either register |
| `no_dshift.S` | With `DSHIFT` = 0 both are illegal, slot illegal in a delay slot, and change nothing |
| `interrupts.S`, `irl_auto.S`, `nmi.S` | IRL 9 masked at SR.I 15 and 9 and taken at 8, with the external vector (VECMD = 1) and the auto vector (VECMD = 0); NMI at SR.I 15 |
| `sleep_wake.S` | SLEEP waits for IRL 9, which the bench gives while the CPU sleeps; the handler returns after the SLEEP |
| `manual_reset.S` | NMI low from reset (`+NMI_LOW`): PC and SP from vectors 2 and 3, SR.I 15, VBR 0, ICR.NMIL 0, no NMI |
| `onchip_access.S` | HM table 4.6: longword accesses in FE00-FEFF, byte accesses in FF00-FFFF and TAS.B on chip raise vector 9 after the instruction, also in a delay slot; the legal sizes do not |
| `intc.S` | Every INTC register: writable bits by 16-bit access, distinct values in all at once, byte access, VCRDMA0/1; IRL 10 and the DIVU at level 10 at once: IRL (auto vector) first, then the DIVU |
| `divu.S` | The DIVU: 32/32 and 64/32 in every sign combination, read before the division ends; overflow by H'80000000 / -1, zero divisors and 64-bit quotients, and the -2^31 edges, with OVFIE 0 and 1; OVF sticking; 16-bit access to DVCR and VCRDIV; OVFI masked at SR.I 15 and 10, taken at 9 |
| `frt.S` | The FRT: reset values and writable bits; TEMP (a high-byte read loads it, a low-byte write uses it); OCRA/OCRB by OCRS; input capture of a stopped FRC on the bench's falling and rising FTI edges; ICF's read-then-write clear; counting, overflow, compare match with CCLRA; ICI, OVI and OCI |
| `wdt.S` | The WDT: reset values, keys, TME clearing WTCNT; interval overflow, OVF cleared by a write of 0 without a read (VERIFY Q); ITI; watchdog mode's WOVF and RSTCSR writes |
| `bsc.S` | The BSC: reset values, longword and 16-bit reads, the H'A55A key (no key, 16-bit writes ignored), writable bits; the refresh timer's CMF, CMF's clear and CMI |
| `stubs.S` | SCI registers and SSR's fixed H'84; SBYCR; UBC by 16- and 32-bit access |
| `cache.S` | The cache, 87 known answers worked from HM tables 8.3 and 8.4, running in the cache-through area: CCR, CP; fills, hits of each size, LRU order through read hits, write hits and fills, a purged way not preferred; write-through and stale lines; associative purge; OD and ID; TAS.B past the cache; a cached routine changed behind the cache; the data array of each way, an address array write making a line; two-way mode and its RAM; TAS.B address errors in the cache's areas |
| `dmac.S` | The DMAC, 97 known answers: registers; NMIF from a bench NMI; TE, AE and NMIF's read-then-write clear; round robin from reset and fixed priority; byte, word, longword and 16-byte units, every address mode, burst and cycle steal; TCR not a multiple of 4; DEI on both channels; a misaligned source and an on-chip longword destination (vector 10); the DIVU as destination and source; a DMA write behind a cached line; DREQ0 by level and DREQ1 by edge from the bench; cycle steal against a CPU that runs from the cache |
| `sh1_illegal.S` (SH1 = 1) | The nine SH-2-only instructions trap; one in a slot is slot illegal; MULS.W and MAC.W still work |
| 200 random (SH-2), 50 with the cache on, and 50 random (SH-1) | `sh2_random.py`: 2,000 instructions each from every non-branch instruction, every addressing mode, and forward BT, BF, BT/S, BF/S, BRA and BSR with random slot instructions; the cache-on ones purge and enable the cache first, and the bench checks each line fill's order |

The directed programs also check known answers themselves and store a status word,
which must be 0. Both models could share the same misreading of the manual; the known
answers catch that, and the trace comparison cannot. Directed programs build with the
`sh-elf` GCC in `/NAS/tools/sh-elf` (build script `/NAS/tools/src/sh-elf/build.sh`).

## Routed layout on Nangate45

![hit_sh2 routed on Nangate45: the whole die and a close-up](doc/hit_sh2_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 1046 x 1046 µm |
| Cells, without fill and tap cells | 187,071 (40,969 sequential) |
| Cell area, without fill and tap cells | 395,937 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | +2.84 ns |
| Worst hold slack | +0.033 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 107 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

Nangate45 has no RAM of the right shape here, so the 4 KB cache is flip-flops: with its tags, about
38,000 of the total. A real chip would use RAM blocks and be much smaller. Yosys stalls when it reads
the cache array from the converted Verilog, so the memories were turned into flip-flops first, with
Yosys's `memory_map`.

## References

- Hitachi SH-1/SH-2 Programming Manual, 3rd edition (1995) (PM)
- Hitachi SH7604 Hardware Manual, ADE-602-085C Rev. 4.0 (HM)
