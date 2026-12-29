# PlayStation — Gate Definitions

The PS1 core (`FEAT-040`) is built through Gates 0-12, from "the RTL compiles" to
"indistinguishable from real hardware". Each gate lists its goal, its exit criteria (ticked
when met), the modules it exercises and the checks that prove it. Don't skip ahead: a gate
that seems to pass by luck will come back as a regression later. See the
[hardware description](PS1_HARDWARE.md) for what each block does.

`make sim` runs every check that needs no outside image: `top_lint`, `mdec_model`, `mdec_smoke`, `mdec_system`, `cpu_smoke`,
`memory_smoke`, `cpu_trace`, `cpu_trace_fpa`, `cpu_trace_tlb`, `system_trace` and `ddr_trace`. The trace suites run each
program on the RTL and on an R3000A reference interpreter
(`sw/tools/ps1_mips_ref.py`) and require their instruction, register-write and store traces
to match, with timed devices (timers, GPU, SPU, DMA) stepped to the cycles the RTL records.

Since December 8, 2026 `ps1_cpu` is the repository's `mips32_1` in its R3000A mode
(FEAT-051) in place of the vendored aoR3000 core. Every check was run again on it:
`cpu_trace` (66 of 66 programs), `system_trace` (52 of 52) and `ddr_trace` (42 of 42) match
the reference, and `top_lint`, `cpu_smoke` and `memory_smoke` pass. Results quoted under
each gate are from when the gate closed, on aoR3000.

| Gate | Goal | Status |
| --- | --- |--- |
| [0](#gate-0) | Structural sketch | Done |
| [1](#gate-1) | CPU instruction correctness | Done |
| [2](#gate-2) | System bus + memory-mapped boot | Done (2026-12-16: the SCPH-5501 BIOS boots on the ZedBoard) |
| [3](#gate-3) | COP0 exceptions & interrupts | Done |
| [4](#gate-4) | GTE (COP2) bit-exact | Open: needs a GTE conformance ROM |
| [5](#gate-5) | First pixel out | Open: GPUSTAT busy timing; the BIOS logo not yet checked whole on the board since VRAM's 512 rows (rev 1.23) |
| [6](#gate-6) | First sound out | Open: external audio and voices running while off (`FEAT-040`); the BIOS startup chime heard on the ZedBoard (2026-12-16) |
| [7](#gate-7) | Controller I/O | Digital pads done; a memory card kept on the SD card in simulation, not on the board; SIO1 not started |
| [8](#gate-8) | CD-ROM via SD card | On the board, with the BIOS's disc check; XA-ADPCM in simulation, not yet on the board |
| [9](#gate-9) | DMA controller | Done |
| [10](#gate-10) | Boots to the BIOS shell / a real disc's title screen | In progress: the BIOS shell, and `Silent Hill` through its opening film (MDEC done, full speed) to a clean title screen and 3D scenes on the board (rev 1.23, all 512 VRAM rows, `FEAT-091`); needs XA-ADPCM on the board, and the BIOS's own screens checked again whole |
| [11](#gate-11) | Conformance test suites, bit-exact | Not started |
| [12](#gate-12) | Commercial compatibility & cycle accuracy ("perfection") | Not started |

---

<a id="gate-0"></a>

## Gate 0: Structural sketch

Goal: every module in the system has a real port list, and the top level
wires them into one coherent, lint-clean design.

- [x] `ps1_cpu`, `ps1_cpu_coprocessor_2`, `ps1_gpu`, `ps1_spu`, `ps1_ram`,
      `ps1_bios`, `ps1_io`, `ps1_cdrom` each compile as standalone modules.
- [x] `ps1.sv` decodes the real PS1 address map and instantiates every
      sub-module.
- [x] `verilator --lint-only` reports zero errors (UNUSED/UNDRIVEN warnings
      are expected — module bodies are still empty).

Modules: all.

<a id="gate-1"></a>

## Gate 1: CPU instruction correctness

Goal: `ps1_cpu` executes the MIPS I integer instruction set correctly through
its cache and memory interface.

- [x] A directed `hvl/` ROM smoke verifies arithmetic, logic, fixed and
      variable shifts, HI/LO multiply, R0 immutability, taken and not-taken
      branches, and `J`/`JAL`/`JR`/`JALR` control flow through the PS1 adapter.
      It also verifies `SB`, `LB`, `LBU`, `SH`, and `LHU` byte-lane and
      sign-extension behavior, each loaded value used two instructions later.
- [x] Directed coverage of divide, the remaining branch forms, the remaining
      sub-word forms, and cache/load hazards: `sw/cpu/muldiv.S`, `branch.S`,
      `memory.S` and `hazards.S` in `make cpu_trace`.
- [x] R0 immutability and every HI/LO operation (`MULT`, `MULTU`, `DIV`, `DIVU`,
      `MFHI`, `MFLO`, `MTHI`, `MTLO`), including the R3000A divide-by-zero and
      `0x80000000 / -1` results.
- [x] Taken and not-taken branch delay slots plus `J`/`JAL`/`JR`/`JALR` control
      flow are verified by `make cpu_smoke`.
- [x] Delay slots of every branch form (`BEQ`, `BNE`, `BLEZ`, `BGTZ`, `BLTZ`,
      `BGEZ`, `BLTZAL`, `BGEZAL`), and the `BLTZAL`/`BGEZAL` link written whether
      or not the branch is taken.
- [x] The instruction trace matches a reference MIPS interpreter
      instruction-for-instruction: `make cpu_trace` against
      `sw/tools/ps1_mips_ref.py`.
- [x] The load delay slot behaves as on the R3000A: the instruction after a load
      reads the old value (`sw/cpu/load_delay.S`, and 40-80 such reads in each
      random program). `ps1_cpu` is `mips32_1` in its R3000A mode, which has the delay
      slot (the default `mips32_1` interlocks; the aoR3000 core used until December
      2026 needed its `LOAD_DELAY_SLOT` option).

Modules: `ps1_cpu`.

### Checks

`make cpu_trace` builds `hvl/ps1_cpu_trace_tb.sv` and runs
`sw/tools/run_cpu_trace.py`. For each program it runs the image on `ps1_cpu`, with
0 to `CPU_TRACE_WAIT_MAX` (default 3) random wait states on every bus transfer, and
on `sw/tools/ps1_mips_ref.py`, then compares four streams of events: each
instruction that leaves the core's execute stage, completed or trapping there (PC and
word), each register-file write (a load's when it completes, in program order), each store on the bus (address, byte enables, data), and each exception taken
(Cause.ExcCode, Cause.BD, EPC, BadVAddr). The register and
store streams are what make the comparison strict: a wrong value shows up at the
instruction that produced it, even if nothing reads it again.

- **Reference interpreter.** `ps1_mips_ref.py` is a MIPS I integer interpreter written
  for this gate, following DuckStation's interpreter (`src/core/cpu_core.cpp`): load
  delay slots, LWL/LWR forwarding of a pending load, the R3000A divide edge cases,
  `BLTZAL`/`BGEZAL` linking when not taken, MULT/DIV results available at once (so
  a later HI/LO write wins), all of kuseg, kseg0 and kseg1 mapped to physical memory
  with no TLB and no data cache, and the scratchpad and cache-control register inside
  the CPU, and since Gate 3 COP0 and exceptions. It is not DuckStation itself (that
  cross-check belongs to Gate 11). It stops on what it does not model: the TLB
  registers, undefined GTE opcodes, and the rest of kseg2 (the COP0 debug registers are
  modeled since 2026-12-12, and DCIC's trace break since 2026-12-13; not its
  jump-redirection break).
- **Directed programs** (`sw/cpu/*.S`, built with `MIPS_CROSS`, default
  `mips-linux-gnu-`; where there is no cross gcc, as on Ubuntu 26.04, which ships only
  `binutils-mips-linux-gnu`, `run_cpu_trace.py` preprocesses with the host's gcc and
  assembles and links with `MIPS_CROSS`'s `as` and `ld`): `alu`, `shift`, `muldiv`, `branch`, `memory`, `hazards`,
  `load_delay`, `hilo_overlap`, `memory_map`. Each
  checks its own results against values worked out from the R3000A rules and ends
  by storing a status to the bench's control port at physical `0x1F802100`, so a
  program has to pass on the reference model and match on the RTL. Breaking the
  model's DIV-by-zero, `BLTZAL` link or `LWR` merge makes `muldiv`, `branch` or
  `memory` report the matching check.
- **Random programs** (`sw/tools/ps1_cpu_random.py`, `CPU_TRACE_SEEDS`, default 1-20,
  2,000 instructions each). The generator runs the reference model in lockstep, so
  it knows every operand: `ADD`/`ADDI`/`SUB` appear only where they cannot overflow,
  and branches are forward with known outcomes (plus the back edge of short counted
  loops). It seeks out the R3000A's corners: about a quarter of loads have their
  target read in the delay slot, others have it written or loaded again, and HI/LO
  writes land while a MULT or DIV is still running. Code alternates between the BIOS
  (kseg1) and main RAM (kseg0, through `ps1_cpu`'s instruction cache). Data goes to a
  kseg0 window, a kseg1 window, a kuseg or kseg1 alias of the kseg0 window, and the
  scratchpad, and a few accesses use the cache-control register. `--no-hazards`
  restores the interlock-safe programs of the first version.
- **Results.** All 29 programs match. A wider run also matched: seeds
  1-200 at 0, 3 and 8 maximum wait states (600 programs), and 20 programs of 20,000
  generated instructions each. Flipping one register value, dropping one register
  write, changing one store's byte enables or one instruction word, or removing the
  end-of-test store in an RTL trace each fails the comparison.

<a id="gate-2"></a>

## Gate 2: System bus + memory-mapped boot

Goal: the CPU can fetch and execute real code out of `ps1_ram`/`ps1_bios`
over the shared system bus.

- [x] The wrapper explicitly adopts the MIPS reset-vector contract: the CPU
      fetches from virtual `0xBFC00000`, mapped to physical `0x1FC00000`, and
      BIOS decode is anchored at that physical reset window.
- [x] A real BIOS image runs from the physical reset window: the user's SCPH-5501 on the
      ZedBoard (2026-12-16), in the PS DDR through `ps1_ddr` (the image is never committed).
- [x] Load/store byte-enables (`LB`/`LH`/`LW`/`SB`/`SH`/`SW`) round-trip
      correctly through `ps1_ram`: `make system_trace` runs every load and store
      form through `ps1.sv` and `ps1_ram`, and a lane bug in `ps1_ram` fails it.
- [x] Main RAM repeats four times through the first 8 MB, and every access gets an
      acknowledgement: `ps1.sv` decodes RAM up to `0x007FFFFF`, and an open-bus
      responder answers addresses no slave decodes and writes to the BIOS (reads
      `0xFFFFFFFF`, writes dropped). The PS1 raises a bus error for some of these regions (Gate 3).
- [x] The GPU, SPU, controller I/O and CD-ROM stubs answer their registers
      (`BUG-047`): each acknowledges every access a cycle later,
      reads 0, drops writes and holds its outputs inactive, interrupt lines low. Their status bits come
      with Gates 5-8; see [Peripheral registers](PS1_HARDWARE.md#6-peripheral-registers).
- [x] Scratchpad reads/writes (internal to `ps1_cpu`) never appear on the
      external bus: `ps1_cpu` serves physical `0x1F800000`-`0x1F8003FF` from its
      own 1 KB block RAM (`sw/cpu/memory_map.S`; the trace bench reports any bus
      access there).
- [x] Data accesses are never cached: `mips32_1`'s R3000A mode has no data cache
      (`memory_map.S`: a kseg1 store is visible through kseg0 at once).
- [x] kuseg and kseg2 addresses are not translated: the R3000A mode has no TLB, so the
      BIOS's kuseg I/O addresses (`0x1F801xxx`) map straight through. The kseg2
      cache-control register at `0xFFFE0130` lives in `ps1_cpu`, beside the core.
- [x] The BIOS's instruction-cache flush works: with `SR.IsC` set and the
      cache-control register's tag-test bit set, a store invalidates the line it
      addresses and reaches no memory; bit 11 enables the cache; a write to the
      register takes effect for the next instruction, even with `SR.IsC` set
      (`sw/cpu/icache.S`; see [Instruction cache](PS1_HARDWARE.md#instruction-cache)).
- [x] The root counters at `0x1F801100` count, reset at their targets, raise
      IRQ4-6 and synchronize to the blanking signals (`hdl/ps1_timers.sv`,
      `sw/cpu/timers.S`); they
      count the GPU's video timing (`sw/cpu/gpu_timing.S`). See
      [Root counters](PS1_HARDWARE.md#7-root-counters-ps1_timers).
- [x] `o_bus_ack` wait-stating is honored — a slave holding ack low stalls
      the CPU correctly; `make cpu_trace` runs every program with random wait
      states.

Modules: `ps1_cpu`, `ps1_ram`, `ps1_bios`, `ps1_timers`.

### Checks

The BIOS flushes the cache by setting `SR.IsC` and the register's tag-test bit (2) and
storing to every line's address: each such store invalidates its line and changes no
memory. `ps1_cpu`'s instruction cache provides this from the core's isolated-store
output (see [Instruction cache](PS1_HARDWARE.md#instruction-cache)); the reference
interpreter models a 4
KB cache of 16-byte lines that fills only the word fetched, so it predicts a stale hit
only for code that has run.

`sw/cpu/icache.S` runs a two-line routine from kseg0 and changes it in memory between
calls: the cached copy keeps running; after a BIOS-style flush, with the register written
while isolated, the new code runs and the RAM under the flush loop is unchanged; after
invalidating only the second line, through the address of its third word, a call into
the middle of that line and a call from the top see that line fresh and the first line
stale; with the cache off, memory runs. Taking out the invalidation, invalidating one
word instead of the line, or ignoring the enable bit each fails it. Writing the register
through the bus (several cycles late) failed it until the register moved into the CPU
(then aoR3000; since the switch to `mips32_1`, `ps1_cpu`'s bridge, which updates it while
the store is still in execute).

`make system_trace` builds `hvl/ps1_trace_tb.sv`, which instantiates the `ps1` top
level, and runs the Gate 1 programs on it with the same reference comparison
(`CPU_TRACE_TESTS`, and `SYSTEM_TRACE_SEEDS`, default 1-10). Each program reaches
`ps1_bios` through `BIOS_FILE`, the path a board wrapper uses: the runner copies the
image to `ps1_trace_bios.hex` in a per-program directory and starts the simulator
there. Main RAM images are loaded into `ps1_ram`'s byte lanes before reset, and the
bench's control port at `0x1F802100` is answered by the open-bus responder. Both
benches share `hvl/ps1_cpu_trace_monitor.sv`, which writes the trace and reports
exceptions, accesses outside RAM, the BIOS, the interrupt controller, the peripheral
windows and the bench ports, and timeouts.
`ps1_ram` and `ps1_bios` acknowledge in one cycle, so this bench has no random wait
states; `cpu_trace` covers those. all 19 programs match; with
`ps1_ram`'s lane-2 write enable taken from lane 1, `memory` and five of five random
programs fail.

`make ddr_trace` (in `make sim`) builds `ps1_trace_tb` with `+define+PS1_DDR`: `ps1_ddr`
in front of `hvl/ps1_axi_mem_model.sv`, an AXI memory that waits a random 0-12 cycles
at every handshake, preloaded with the BIOS and RAM images. It runs the directed
programs except `timers` and `gpu_timing` (their self-checks count timer ticks against
spin loops sized for fast memory, and here every uncached BIOS fetch goes to the DDR)
and five random and two GTE programs, with the reference comparison, and stops on an AXI
error or an SPU frame overrun. Two broken `ps1_ddr` variants fail it: a cache hit
without the tag compare (`spu`) and a CPU write strobed into the wrong half of the beat
(`memory`).

The reference interpreter models the same registers, and `ps1_cpu_trace_tb` now
instantiates `ps1_spu` and `ps1_cdrom` as the top level does.

`sw/cpu/peripherals.S` makes the writes a BIOS makes early on to the GPU and the
controller ports (GP1 reset and display off, JOY_CTRL and SIO1 resets), then loads
every access size from the first and last register of each window through kseg1,
kuseg and kseg0, from registers preset to all ones, and checks each reads 0 (since Gate 7, the
`JOY_*` registers' own values). On the
stubs as they were before BUG-047, the system bench stalled at its first GPU store
(12 instructions in, 2,000,000 cycles). The trace benches force the interrupt
controller's source lines, so they cannot see the peripherals' interrupt outputs;
`make top_lint`, first in `make sim`, treats any undriven signal under the top as an
error, and failed with 38 of them on the old stubs.

`sw/cpu/cdrom_spu.S` reaches each SPU and CD-ROM register through the lanes it lives in:
halfwords at +0 and +2, word and byte writes, SPUSTAT following SPUCNT and ignoring
writes (alone and as the +2 half of a word write), both ends of the SPU window; the
CD-ROM's status, all four index banks at offsets 1-3, the interrupt enable and its
mirror, the parameter FIFO at 1, 15, 16 and 17 bytes and its reset, word and halfword
reads, and a word write whose lane 2 uses the index from before lane 0 changed it.
With `ps1.sv`'s old SPU or CD-ROM adaptation restored the system bench fails it, as do
6 of 7 broken register variants (index taken from the same access, full a byte early,
bits 5-7 clear, index 2 reading the flags, the whole of SPUCNT in SPUSTAT, a byte write
landing in both bytes); the seventh (SPUSTAT's own storage written) is equivalent, since
SPUSTAT reads from SPUCNT's copy.

Both trace benches can take the timers' three inputs over from a port at `0x1F802108`: a
word store with bit 3 set drives hblank (bit 0), vblank (bit 1) and the dot clock (bit 2),
and bit 3 clear hands them back;

What a counter reads depends on the cycle, which an instruction-level model cannot
know, so the trace monitor writes the cycle of each access to the counters, the
interrupt controller and the port (`T` records) and of each interrupt taken (`Q`
records). `ps1_mips_ref.py` steps its own model of the counters edge by edge to those
cycles, so every count, mode and I_STAT value read is checked exactly, wait states
included. `sw/cpu/timers.S` covers the reset state, holds, ZRET periods (24 reads in a
row at target 5), pulse, toggle, one-shot and repeat interrupts, FFFFh and target
FFFFh, a count written above the target, the /8 prescaler, every sync mode, both
external clocks, a timer interrupt taken by the CPU, access widths, and sweeps that
read the mode as the count reaches FFFFh and acknowledge I_STAT across 31- and
37-cycle pulse periods. It passes on both benches and at 0, 3 and 7 maximum wait
states. Of 22 broken variants (no hold after a write or at the target, ZRET ignored, the
FFFFh event a cycle early, no read clear, toggle or one-shot ignored, target 0 on a mode
write, the /8 phase or enable, sync modes 0, 1, 3 and timer 2's, level-counted dot
clock, byte lanes, upper-lane writes, ZRET at FFFFh, bit 10 in pulse mode, and
`ps1_irq` committing twice), 21 fail it; the 22nd (capturing read data on the second
cycle) is equivalent, since the CPU takes the first cycle's value. Vivado synthesizes
`ps1_timers` (`xc7a35t`) to 167 flip-flops, 313 LUTs (111 LUT6) and 18 CARRY4.

<a id="gate-3"></a>

## Gate 3: COP0 exceptions & interrupts

Goal: the exception/interrupt pipeline the BIOS relies on for nearly
everything (syscalls, IRQs, address errors) works.

- [x] COP0 register set (SR, CAUSE, EPC, BadVAddr) implemented with correct
      field semantics, plus PRId 2 and the MFC0 delay slot (`sw/cpu/cop0.S`). Four
      upstream aoR3000 departures from the R3000 are fixed (see
      [Gate 3 programs](#gate-3)).
- [x] Hardware interrupts (the top-level `i_irq` OR) trap through the
      general exception vector and return correctly via `RFE`
      (`sw/cpu/interrupts.S`, and 9-19 interrupts in every random program).
- [x] `SYSCALL`/`BREAK`/reserved-instruction traps work — the BIOS uses
      `SYSCALL` for its A/B/C function tables. So do Coprocessor Unusable,
      overflow and address errors, in and out of delay slots, in user mode, and with
      `SR.BEV` clear (`sw/cpu/exceptions.S`).
- [x] The interrupt controller (`I_STAT`/`I_MASK` at `0x1F801070`) drives `i_irq`:
      `hdl/ps1_irq.sv` latches each source's rising edge in `I_STAT`, acknowledges
      on a written 0 bit, and drives the CPU through `I_MASK`
      (`sw/cpu/irq_controller.S`). The timers drive bits 4-6 ([Root counters](PS1_HARDWARE.md#7-root-counters-ps1_timers)); VBLANK since Gate 5, DMA (IRQ3) since Gate 9;
      lightpen has no source yet and is tied low.

Modules: `ps1_cpu`, `ps1_irq`.

### Checks

`make cpu_trace` and `make system_trace` run these directed programs, which share
an exception handler at `0xBFC00180` (`sw/cpu/ps1_cpu_exc.inc`) that logs Cause, EPC,
BadVAddr, SR and a count:

- `cop0`: PRId, the SR and Cause write masks, read-only EPC and BadVAddr, and the MFC0
  delay slot.
- `exceptions`: SYSCALL, BREAK, RI, CpU for COP1-COP3 (with Cause.CE), overflow on ADD,
  ADDI and SUB, AdEL and AdES with BadVAddr, a misaligned jump target, exceptions in the
  delay slots of taken and not-taken branches, J and JR (Cause.BD, EPC = the branch),
  the KU/IE stack pushed on entry and popped by `RFE`, the `0x80000080` vector with
  `SR.BEV` clear, and user mode (kernel addresses, COP0 and a fetch from kseg1 all
  fault).
- `interrupts`: software interrupts IP0 and IP1 and the external line IP2, each held
  off by `SR.IEc` and its `SR.IM` bit and taken once both allow it.
- `encodings` (2026-12-11): R3000A decode fidelity. Encodings with junk in fields the
  instruction does not use (rd and sa of MULT/DIV, rs/rt/sa of MFHI/MFLO, rt/rd/sa of
  JR including the MIPS32 hint bit, rs of the shifts with SRL rs = 1 and SRLV sa = 1,
  which MIPS32 R2 reads as ROTR/ROTRV, sa of the register ALU forms, rs of LUI, rt of
  BLEZ/BGTZ, bits 10:0 of MFC0/MTC0/MFC2/MTC2) run as their canonical forms and take
  no exception (psx-spx: unused bits "do not necessarily trigger exceptions"); all 32
  REGIMM rt values, with a negative and a positive rs, branch on rt bit 0 and link
  only for rt = 10h/11h (DuckStation's decode); a misaligned store with `SR.IsC` set
  raises AdES. Generated by `sw/tools/ps1_gen_encodings.py`. On the RTL before the
  fix a MULT with rd != 0 did nothing, every REGIMM rt but the four canonical ones
  was RI, and the isolated store took no exception.
- `debugregs` (2026-12-12): the COP0 debug registers (psx-spx "COP0 - Debug
  Registers"). BPC, BDA, BDAM and BPCM read back in full and DCIC through
  `0xFF80F03F`; TAR ignores MTC0; MFC0/MTC0 with r0, r2, r4 or r10 is RI and r16/r17/r31
  take no exception, also in user mode without CU0. Execution breakpoints: status
  only without DCIC.TR; a kernel PC needs KD; with TR the instruction right after the
  MTC0 traps to `0xBFC00140` (Cause 0x24) and does not run; BPCM `0xFFFFFFF0` traps
  the first word of a 16-byte block; in the delay slot of a taken branch Cause is
  `0xC0000024` and TAR the target, of a branch not taken `0x80000024` with TAR
  unchanged; a trap in a load's delay slot lets the load complete. Data breakpoints:
  DR without TR sets DB, DA and R and the load reads; DR ignores a store; DW with TR
  stops a byte store inside the word; DR with TR leaves the load's register alone; an
  address outside BDAM does not match; a misaligned matching load takes AdEL with the
  status bits set; a kuseg address needs UD. In user mode a UD breakpoint traps kuseg
  code and RFE returns to it. Breaking the access gate, Cause.BT or the RI decode
  each fails it.
- `trace` (2026-12-13): DCIC's trace break (DCIC.TE). psx-spx defines it only as
  "break on branch/jump/call/etc." and neither emulator builds it, so the core and the
  reference model follow a stated choice: the target of a taken branch or jump (the
  instruction after its delay slot) is the event. The program checks: TE without TR sets
  T and DB and the target runs; a branch not taken and straight-line code make no event;
  with TR a taken BEQ, J, JAL, JR, JALR and BGEZAL each trap at the target (Cause
  0x24, EPC = the target, the delay slot ran, the target did not); a kernel target needs
  KD; a BPC match on the target gives one trap with DB, PC and T; a delay slot that
  traps makes no event (else the debug stub would trap again); and a target whose fetch
  faults (JR to 0x00000002, UD) takes AdEL with T still set. Eight RTL mutations (no
  event, a branch not taken counting, the event kept across an exception, no T, no DB,
  the trap beating a faulting fetch, the trap without TR, TE not required) each fail it
  or `debugregs`.
- `fpa` (2026-12-12; `make cpu_trace_fpa` only): the R3010 FPA of `mips32_1`'s R3000A
  mode. A PS1 has none, so this runs on a second build of `ps1_cpu_trace_tb` with
  `FPU_ENABLE = 1` (`-GFPA=1`), against `sw/tools/r3010_ref.py` (IDT 79R3081 manual,
  chapters 3 and 6; unit tests in `r3010_ref_test.py`), and `cpu_trace_fpa` runs every
  `cpu_trace` program there too. It checks FCR0 `0x300` and the FCSR mask, the
  MFC1/CFC1 delay slots, each single-precision operation in each rounding mode,
  compares with BC1T/BC1F, and untrapped Z, O and I. With SR.IEc clear, 21 encodings
  and operands raise Unimplemented (Cause.E with IP5 pending and the destination
  unchanged): a denormal operand, tiny results (exact, rounding to a denormal and
  rounding to zero), invalid operations with Enable.V clear, SQRT.S, ROUND.W.S, odd FPRs,
  MFHC1 and BC1 with rt = 2. With SR.IEc and IM5 set the FPA's interrupt is taken at
  the operation (ExcCode 0, EPC the operation or its branch); enabled V, Z, O and I
  trap the same way; a CTC1 or an operation that raised the interrupt while it was
  masked is taken later. In the bench's interrupt replay, an interrupt whose EPC is the
  FPA operation itself counts as that operation's trap. Ten RTL mutations (the FCSR
  mask, FCR0, each E rule, the IP5 wiring, the trap gate) each fail it.
- `fpa_double` (2026-12-12; `make cpu_trace_fpa` only): the R3010's double precision,
  on the same bench and model. A double is an even/odd pair, the low word in the even
  register; the expected values come from the host's binary64. It checks the pair
  layout, ADD/SUB/MUL/DIV/ABS/NEG/MOV.D (MOV.D copies even a denormal and leaves FCSR
  alone), untrapped Z and O, a quiet NaN passed through, C.cond.D with BC1T/BC1F,
  CVT.S.D on exact ties in all four modes and on overflow, CVT.D.S, CVT.D.W and CVT.W.D
  in all four modes. With SR.IEc clear, 15 cases raise Unimplemented with both words of
  the destination unchanged: a denormal in fs, in ft of a compare and as CVT.S.D's
  source (its low word alone is +0, so treating the pair as a single would miss it), a
  product rounding to zero, an exact tiny difference, a signalling NaN and 0/0 with
  Enable.V clear, SQRT.D, CVT.S.D of a quiet NaN and to a tiny single, CVT.W.D of 2^31,
  C.LT.D of a quiet NaN, an odd source, an odd destination and CVT.D.D. With SR.IEc and
  IM5 set, enabled Z, I, V and O trap at the operation. Thirteen RTL mutations (no high
  word written, the pair read wrongly, each double E rule, CVT.S.D overflow, the
  compare's format select, ABS.D, the CVT.S.D/CVT.D.S and result-format decode) each
  fail it.
- `tlb` (2026-12-12; `make cpu_trace_tlb` only): the R3000 TLB of `mips32_1`'s R3000A
  mode, on a bench built with `TLB_ENABLE = 1` (`-GTLB=1`; the PS1 itself has no TLB).
  The reference is `sw/tools/r3000_tlb_ref.py` (IDT 79R3081 manual, chapters 5 and 6;
  unit tests built in), which `ps1_mips_ref.py --tlb` uses. Random counts down every
  clock, so the monitor writes a `W <random>` record before each TLBWR and each MFC0 from
  Random, and the interpreter replays those values. The program checks the reset state
  (Random 63, Index, TS clear), the register masks, TS read-only, TLBR and TLBP (P on a
  miss); translation by PID and by G, a kseg2 page, N; TLBL, TLBS and Mod with BadVAddr,
  Context.BadVPN and EntryHi.VPN loaded and the PID kept; a UTLB miss at `0xBFC00100`
  and a kseg2 miss at the general vector; a misaligned load or store to an unmapped page
  (AdEL/AdES win, Context and EntryHi untouched); fetch misses, including a delay slot
  that crosses into an unmapped page (Cause.BD); user mode running from a mapped page
  (a mapped load, a kseg2 AdEL, TLBP as CpU); TLBWR, and the manual's UTLB refill
  handler filling the TLB from a page table; SR.TS set by a double match; Random moving
  and staying within 8-63 over 64 samples; and TLBR keeping N and D apart. Twenty-two RTL
  mutations each fail it: the UTLB vector, PID ignored, no Mod, V ignored on either side,
  kseg2 unmapped, TLBWR at Index, Random frozen or not wrapping at 8, no Context.BadVPN or
  EntryHi.VPN, Context on AdEL, no TS or a writable TS, TLBP without P, MTC0 Index
  writing P, the EntryHi mask, a TLB exception beating AdE, the highest matching entry
  winning, a kseg2 miss at the UTLB vector, N and D swapped on TLBR, and user-mode kseg2
  looked up.
- `irq_controller`: `I_MASK` keeps bits 0-10; an `I_STAT` bit is set by a rising
  source edge, holds when the source falls, is not set again by a source that stays
  high, and clears on a written 0; byte and halfword writes leave the other lanes; a
  masked bit interrupts once unmasked, and only enabled sources raise IP2.

Both benches put the same interrupt controller (`ps1_irq`) in front of the CPU, so
both run the same programs: a word store to a port at `0x1F802104` drives its eleven
source lines (bits 10:0); the system bench forces them over the peripherals' lines.
Putting a level-triggered `I_STAT`, ignored byte enables or an unmasked output into
`ps1_irq` each fails `irq_controller`. When an interrupt is taken is a matter
of timing, which an instruction-level model cannot predict, so the runner replays it:
the RTL runs first, and the reference model takes each interrupt at the same
instruction, checks that it was pending and enabled there, and counts how many
instructions late the RTL was (at most 6 in the random programs). Every random program
now also raises the line at random points, with a handler that lowers it; across 600
random programs, 9,196 interrupts landed in load delay slots (2,938), branch delay
slots (711), right after a branch's delay slot (963) and right after a MULT or DIV
(213), and all matched. An interrupt between a load and its delay-slot instruction lets
the load land first, so the generator keeps any value that depends on that out of
branch decisions and possible overflow traps.

<a id="gate-4"></a>

## Gate 4: GTE (COP2) bit-exact

Goal: every GTE instruction produces bit-identical results to real
hardware, including its documented overflow/saturation quirks.

- [x] All data/control registers (32 + 32) implemented per the COP2
      register map, with the CPU's COP2 transfers (MFC2, CFC2, MTC2, CTC2, LWC2,
      SWC2) reaching them (`sw/cpu/gte_regs.S`; see [GTE registers](PS1_HARDWARE.md#gte-registers)).
- [x] RTPS/RTPT, NCLIP, AVSZ3/4, and the rest of the GTE opcode set
      implemented: all 22 commands, MVMVA's bugged cv=2 translation included
      (`sw/cpu/gte_cmds.S`, `sw/cpu/gte_colour.S`; see [GTE commands](PS1_HARDWARE.md#gte-commands)).
      Bit-exactness is settled by the conformance ROM below.
- [ ] Passes a GTE conformance test ROM (e.g. Amidog's PSX GTE test)
      bit-exact.

Modules: `ps1_cpu_coprocessor_2`.

### Checks

Vivado maps the register file to 1,907 flip-flops on an Artix-7.

`sw/cpu/gte_regs.S` writes and reads back registers of every kind, the SXY FIFO,
IRGB and ORGB with saturation, six LZCS values, FLAG's mask and error bit, the MFC2 and
CFC2 delay slots, LWC2 and SWC2 through the same rules, and the misaligned and CU2-clear
cases of LWC2 and SWC2. Random programs move random values through every GTE register.
An H stored unsigned, no SXYP push, the wrong FLAG summary bits, unsaturated ORGB, or
MFC2 without a delay slot each fails `gte_regs`; the last two also fail random programs.

Vivado maps the GTE to 53 DSP48 slices, 2,056 flip-flops and 1,574 LUT6 on an Artix-7
(timing not checked; the division chains three multipliers in a cycle).

`sw/cpu/gte_cmds.S` checks geometry cases with results worked out by hand (an identity
rotation, a point at depth 0x400 with H = 0x200, a right triangle, Z averages,
saturating squares, a cross product, a MAC1 overflow, a divide overflow, and MVMVA's
cv=2 with flags from its discarded part). `sw/cpu/gte_colour.S` does the same for the
fourteen colour commands. Its light matrix halves and its colour matrix is the
identity, so swapping them shows. It covers lighting with BK, colour times IR, depth
cueing halfway to FC, DPCS with lm set, DPCT's walk through the FIFO, GPF and GPL,
colour saturation at both ends, a MAC of -1, and a MAC1 overflow in the depth cue. Both
programs read each result straight after its command, so every read waits out the busy
time. GTE-mode random programs (`CPU_TRACE_GTE_SEEDS`, default 1-10;
`SYSTEM_TRACE_GTE_SEEDS`, 1-5) load plausible or fully random values (colour-sized IR,
IR0, BK and FC half the time), run any of the 22 commands with random fields, and read
every result, the colour FIFO and FLAG back. Across 40 of them every colour command
produced both in-range and saturated colours, and every FLAG bit came up.

Each of these broken variants fails `gte_cmds` or `gte_colour` (the colour and cv=2 ones
also fail some of 20 random GTE programs):

- geometry: no 44-bit wrap between steps, RTPS's IR3 flagged the ordinary way, an ideal
  division in place of UNR, SX saturating one value early, OTZ from the 32-bit MAC0, or
  aoR3000 ignoring `cop2_busy` (these six predate `gte_colour`);
- colour: lm in the depth cue's first half, MAC / 16 for the FIFO, DPCT reading RGBC,
  CODE from the old RGB2, the light matrix in place of the colour matrix, a FIFO that
  does not shift RGB0, GPL without its shift, no `<< 4` on colour times IR, the colour
  flags reversed, the depth cue's second half recomputing its start, NCT doing one
  vertex, or RGBC's bytes sign-extended;
- cv=2: FC added normally, no IR flag from the discarded part, or the first product
  kept.

these matched too, with all 22 commands in the mix: 300 GTE programs on
`ps1_cpu` (100 each with up to 0, 3 and 7 wait states), 10 of 20,000 instructions, and
50 on the `ps1` top. Before cv=2 went in, 240 more GTE programs on `ps1_cpu`, 50 on the
`ps1` top and 100 constrained-random ones matched.

Interrupts at GTE commands (settled 2026-12-18): on the hardware an interrupt can land on
a command, which then runs while EPC points at it, and the BIOS's handler skips it. Our
CPU killed the command, so the BIOS's skip lost it (`Silent Hill`'s wiped textures and
hang on the ZedBoard). It now takes the interrupt at the next instruction. The reference
model runs a command it is interrupted at, the random GTE programs raise interrupts around
their commands with the BIOS's kind of handler, and `gte_irq.S` counts the commands; all
three fail on the old CPU.

<a id="gate-5"></a>

## Gate 5: First pixel out

Goal: `ps1_gpu` accepts GP0/GP1 commands and produces a stable video
signal.

- [x] GP0 command decode for at least flat-shaded polygons/rectangles and
      VRAM fill; every drawing command now works. VRAM fill, CPU-to-VRAM, VRAM-to-CPU and VRAM-to-VRAM copy work
      through a 16-word command FIFO (`sw/cpu/vram.S`), and so do flat
      rectangles with the draw offset, drawing area, mask bits and
      semi-transparency (`sw/cpu/rect.S`), and flat triangles and quads
      (`sw/cpu/tri.S`, `sw/cpu/tri_random.S`) and Gouraud-shaded ones
      with dithering (`sw/cpu/shade.S`, `sw/cpu/shade_random.S`);
      and textured rectangles (`sw/cpu/texrect.S`) and textured
      triangles and quads, flat or shaded (`sw/cpu/texpoly.S`,
      `sw/cpu/texpoly_random.S`) and lines and polylines, flat or
      shaded (`sw/cpu/lines.S`, `sw/cpu/lines_random.S`). See
      [VRAM and transfers](PS1_HARDWARE.md#vram-and-transfers), [Flat rectangles](PS1_HARDWARE.md#flat-rectangles),
      [Flat triangles](PS1_HARDWARE.md#flat-triangles), [Gouraud shading](PS1_HARDWARE.md#gouraud-shading),
      [Textured rectangles](PS1_HARDWARE.md#textured-rectangles),
      [Textured polygons](PS1_HARDWARE.md#textured-polygons) and [Lines](PS1_HARDWARE.md#lines).
- [ ] GPUSTAT reflects real timing (ready-for-command, ready-for-DMA,
      display-enable bits). The display-enable, interlace-field and odd-line bits
      do, and the ready bits follow the FIFO and the executor
     ; drawing will add to how long the GPU stays busy.
- [x] The video timing (NTSC and PAL lines and frames, interlaced fields, hblank,
      vblank from GP1(07h), the dot clock by width) drives VBLANK (IRQ0) and the
      timers, and GP1 display control, the GP0 rendering attributes and GPU info
      behave as on a v2 GPU (`sw/cpu/gpu.S`, `sw/cpu/gpu_timing.S`). See
      [Display control and video timing](PS1_HARDWARE.md#display-control-and-video-timing).
- [x] `o_vga_hsync`/`vsync`/`r`/`g`/`b` produce a locked, correctly-timed
      picture on real VGA hardware: the ZedBoard GPU demo's scene on a monitor,
      matching the reference model's picture (see
      [VGA scan-out](PS1_HARDWARE.md#vga-scan-out)).
- [ ] The BIOS boot logo renders correctly — the traditional first visual
      milestone for any PS1 reimplementation. On the ZedBoard (2026-12-16) the Sony
      and PlayStation logos draw, but they are 480-line pictures and that build's 256
      VRAM rows wrapped them. Since rev 1.23 (2026-12-19) the ZedBoard build has all 512 rows
      in the PS DDR (`FEAT-091`); the logo has not been checked whole on the board since.

Modules: `ps1_gpu`.

### Checks

Both trace benches instantiate `ps1_gpu`, and the trace monitor timestamps GPU accesses
like the timers'; the reference interpreter steps its own model of the GPU's timing
together with its timers, so every GPUSTAT, GPUREAD and timer value read is checked
exactly. `sw/cpu/gpu.S` checks the registers: power-up and GP1(00h) values, the E1h and
E6h bits in GPUSTAT, GPU info for every index and every command 10h-1Fh, the display mode
bits, display enable, DMA direction and request, the GPU interrupt in GPUSTAT and I_STAT,
and that GP1(05h)-(07h), (09h), unused GP1 commands and an unused GP0 word leave GPUSTAT
alone. `sw/cpu/gpu_timing.S` (about two frames, 1.2 million cycles) checks bit 31
alternating by line, timer 1 counting hblanks and timer 0 dots at every width, timer 0
synchronized to hblank, a VBLANK interrupt taken by the CPU at a shortened Y2, timer 1
counting only in vblank, the interlace field changing at the frame wrap, bit 31 as the
field in 480i, Y1 = Y2, the odd field's missing line, and PAL lines read through timer 0
zeroed at each hblank. Both pass on both benches and at 0, 3 and 7 maximum wait states.
All 18 broken variants (one tick per clock, NTSC lines of 3412 ticks or frames of 262
lines, hblank a tick short, Y1 winning a tie, bit 31 set in vblank, bit 13 not forced,
equal or unchanging fields, 320 pixels at /7, GPUREAD cleared by reset, index 6 changing
it, no DMA request for CPU-to-GP0, the dot not restarted, E1h bit 12 in GPUSTAT 15, PAL
lines of NTSC length, 11h not GPU info, timing from line 0) fail one of them. Vivado
synthesizes `ps1_gpu` (`xc7a35t`) to 232 flip-flops, 267 LUTs (52 LUT6) and 23 CARRY4 with
no critical warnings; it trims the display start X, horizontal range and VRAM-size
registers until scan-out uses them.

`sw/cpu/vram.S` writes a 4 x 2 block and reads it back (GPUSTAT bit 27 while sending
and after), an odd width each way, a fill (rounding, colour, the pixels either side),
a copy with the mask bit set, a transfer that wraps around VRAM, a transfer stopped by
GP1(01h), and a FIFO overrun during a long fill (bits 25 and 28 clear, the 16th word
kept). It passes on both benches. Of 14 broken variants (fill x or width not rounded,
colour channels swapped, an odd width's extra pixel written, no mask bit, a 15-word
FIFO, no GPUREAD wait, the two pixels swapped, GP1(01h) ignored, ready for DMA while
busy, bit 27 only between reads, a one-row fill, copy source and destination swapped,
idle with words in the FIFO), 13 fail it. The 14th cannot be seen from the CPU: an idle
executor empties the FIFO on the very next cycle. Vivado synthesizes `ps1_gpu` with its
VRAM for the `xcku035` to 240 RAMB36 (VRAM, parity bits included), 980 flip-flops (512
of them the FIFO), 1,840 LUTs and one DSP (the transfer size), with no critical warnings.

`sw/cpu/rect.S` checks a variable rectangle and its neighbours, the three fixed sizes,
the draw offset, a rectangle starting left of x = 0, clipping to a small drawing area
on all four sides, setting and honouring mask bits, all four blend modes against
hand-worked values, a zero size, a long rectangle keeping the GPU busy, and the
parameter words of a triangle, a shaded textured quad, a textured rectangle, a line and
both kinds of polyline (any word taken as a command would draw a stray dot). It passes
on both benches. All 17 broken variants (no offset, the y offset from x, an unsigned
x, an exclusive or missing drawing-area edge, wrong fixed sizes, no mask check, no
semi-transparency, each blend mode wrong, short polygon or textured-rectangle
parameter counts, a terminator accepted in any slot, ready for DMA while drawing) fail
it.

The reference interpreter computes each row's span from exact fractions rather than
from edge walkers, so it checks the RTL against the rule, not against itself.
`sw/cpu/tri.S` checks hand-worked rows (top inclusive, bottom and right exclusive), the
same triangle in all six vertex orders (compared word for word), a quad drawn
additively over grey where every pixel must be grey plus red exactly once (no gap or
overlap on the diagonal), culling at 1024 and 512 against drawing at 1023 and 511,
a collinear triangle, the offset with drawing-area clipping, and the mask check.
`sw/cpu/tri_random.S` draws 48 random triangles (an LFSR, vertices from 16 pixels
outside to 16 beyond a clipped 32 x 32 area, random colours and semi-transparency) and
reads every pixel back: about a fifth of the 24,576 words read are drawn pixels, and
all match. Both pass on both benches. Of 13 broken variants (bottom row drawn, long
edge rounded down, right edge inclusive, no width cull, culling at 1023 or 513, the
flat-top side flipped, a late remainder carry, truncating division, the quad's second
half from the wrong vertices, an incomplete sort, no y offset, no row clip), 12 fail;
the late carry is equivalent, since a remainder equal to dy rounds up to the same pixel
and steps on identically.

The reference interpreter evaluates the closed form at every pixel. `sw/cpu/shade.S`
checks a red ramp of 4 per pixel by hand, the dither pattern of a uniform quad against the
matrix and the same quad undithered, dither clamping at 0 and 255, a four-colour
semi-transparent quad, and tall triangles and a quad where two vertices tie for the origin
(the other choice moves the result by the truncation error times their distance, so they
are 300 rows apart). `sw/cpu/shade_random.S` draws 48 random shaded triangles with random
colours, dithering on every other one, and compares every pixel. Both pass on both
benches. All 12 broken variants (no half bias, dither axes swapped, dithering always on,
no clamp at 0, steps shifted by 11, floor division, the origin always v0, a strict tie
test, the old quad split, no per-pixel step, NY's sign, the flat colour) fail them; the
tie and quad-split variants were caught only once the tied vertices were far apart.

`sw/cpu/texrect.S` checks, against hand-worked values, 15-bit, 4-bit and 8-bit texels with
a transparent one, modulation clamping one channel and halving another, the window, the x
flip, a rectangle clipped on the left, semi- transparency only for texels with bit 15, the
stale CLUT and its reload after GP0 01h, and the mask bit on a 16 x 16 rectangle. It
passes on both benches, and all 13 broken variants (window or flip ignored, transparent
texels drawn, blending every texel, a shift of 6, raw modulated, the CLUT reloaded every
time or kept past GP0 01h, the 8-bit byte or 4-bit nibble order swapped, clipping not
moving the texture, bit 15 cleared on blending, the CLUT x not scaled) fail it.

`sw/cpu/texpoly.S` checks against hand-worked values: a raw 15-bit triangle with E1h's
flip, dither and another page set (u follows x, not flipped or dithered, and GPUSTAT shows
the new page with the dither bit kept, while a rectangle afterwards still flips); a 4-bit
CLUT triangle; modulation by 808080h with and without dithering; shaded modulation of a
red ramp; an 8-bit CLUT triangle; an 8 x 8 raw quad across its two triangles; a shaded raw
semi-transparent quad (12 words) whose page word sets the blend mode; and the window.
`sw/cpu/texpoly_random.S` draws 48 random textured primitives (every command 24h-3Fh with
the texture bit, random colour mode and blend mode, random colours, UVs and vertices
clipped by the drawing area, dithering on every other one) over random texels and a random
CLUT and compares every pixel. Both pass on both benches. All 10 broken variants (no half
bias on U and V, flips applied to polygons, no dithering of textured polygons, the
modulated value shifted by 7 before the dither, the page not taken from the second UV
word, the CLUT taken from it, the wrong dy gradient for U and V, the command's colour on a
shaded polygon, U and V not stepped per pixel, the window ignored) fail one of them, and 8
fail `texpoly.S`.

The reference interpreter computes the same in 64-bit integers. `sw/cpu/lines.S` checks
against hand-worked values: both ends of a horizontal line, the swap, a 45-degree
diagonal, slope 1/2 down and up (the dy < 0 bias moves the up line's second pixel a row),
a shaded ramp, a dithered flat line, a semi-transparent line, a polyline followed by a
one-pixel line, a shaded polyline whose vertical segment swaps, |dx| = 1024 culled and
1023 drawn, clipping to the drawing area, and a vertical shaded line whose swap changes a
truncated colour. `sw/cpu/lines_random.S` draws 48 random lines and polylines (every
command 40h-5Fh, two to five vertices, random blend mode and colours, dithering on every
other one) and compares every pixel. Both pass on both benches. Of 11 broken variants (no
x bias, the y bias always or never, no swap, swapping only when x0 > x1, colour steps
rounded like x and y, x and y steps truncated, k pixels instead of k + 1, flat lines
undithered, culling only above 1024, no colour half bias), 10 fail them; the eleventh
cannot draw differently, because k is held in 10 bits and a 1024-wide segment would wrap
to a single pixel outside the drawing area.

Its `make sim` captures one VGA frame from the RTL and compares all 307,200 pixels with
the picture the reference model's GPU draws from the same ROM; they match. The trace
benches clock `i_vclk` from the system clock;

<a id="gate-6"></a>

## Gate 6: First sound out

Goal: `ps1_spu` generates audio the BIOS itself exercises before any game
does.

- [x] Voice ADSR envelope and ADPCM decode implemented for at least one
      channel: all 24 voices, with interpolation, volumes, noise and pitch
      modulation (see [SPU voices](PS1_HARDWARE.md#spu-voices)).
- [x] The private 512 KB sound RAM read/write path is correct: written through
      1DA6h/1DA8h, read by the voices, written by the capture buffers, written and
      read by DMA channel 4).
- [x] Reverb and the sound RAM interrupt (SPU DMA is done): see
      [Reverb and the interrupt](PS1_HARDWARE.md#reverb-and-the-interrupt).
- [x] The BIOS startup chime plays correctly on `o_aud_l`/`o_aud_r`: heard on the ZedBoard
      with the SCPH-5501 BIOS (2026-12-16), by ear, not compared sample by sample.

Modules: `ps1_spu`, `ps1_spu_ram`.

### Checks

The trace benches log each sample as an `A` record, and the reference interpreter
(`Spu` in `sw/tools/ps1_mips_ref.py`, stepped with the other timed devices) must make
the same samples up to the end-of-test store; SPU accesses are timed (`T`). Every
program now checks the audio, silence included. `sw/cpu/spu.S` fills sound RAM with
five blocks (filters 0-4, shifts 0, 2, 4, 9 and 13, loop start, end with and without
repeat) and plays four voices: an exponential attack with decay and decreasing
sustain, a swept volume, pitch modulation and noise; then key off, a pitch above
3FFFh, direct ADSR-volume and repeat-address writes, a main volume sweep, a second key
on and SPUCNT bit 15 cleared, reading the live registers on the way.
`sw/cpu/spu_random.S` writes 32 random blocks and runs 16 rounds of eight voices with
random registers, mute, key on and off sets and waits. In `make sim` they compare 453
and 1,821 samples on the CPU bench (with wait states) and 324 and 1,304 on the system
bench. All 18 broken variants fail them: shift 13 not taken as 9, a wrong filter coefficient, two
Gaussian weights swapped, a 3-frame key-on delay, no ENDX at a loop end, loop starts
ignored, a step limit of 4000h, pitch modulation ignored, no exponential slowdown
above 6000h, decay to sustain level x 800h, volume sweeps never ticking, mute
ignored, key on every frame, key off ignored, the noise feedback without its xor, an
end without repeat leaving the voice on, decoding one sample short, and an ADSR write
keeping the envelope counter.

`sw/cpu/spu_reverb.S` sets every reverb register for a 256-halfword buffer, so the
buffer address wraps every 512 frames. Its offsets leave a read between each write and
the next write below it, so each value written is read before it is covered and both
inputs reach the output. (A first layout let the left side's writes be covered
unread, which hid a broken mute.) It uses a negative vRIN and one m register of 0,
whose "- 2" wraps below the buffer's start. It plays two voices into the reverb and
one dry, then a key off, the master enable off, the voices muted and an ESA write that
moves the buffer; every audio sample is compared. Its interrupt checks cover:
- a capture write, not counted with RAM_CTRL 0, then counted, in the odd 8-byte half
  of a 16-byte block;
- a 1DA8h write;
- a voice's block;
- the reverb buffer;
- the acknowledge;
- SPUCNT bit 6 without bit 15.

`sw/cpu/dma.S` checks a DMA write and a DMA read that hit the address (the write's hit
comes as the FIFO drains, so it waits for SPUSTAT bit 10 to clear).

`sw/cpu/spu_fifo.S` (system and DDR traces only: it needs the DMA) checks the transfer
FIFO and SPUSTAT's busy bit: DMA writes in FIFO-sized blocks and reads back in blocks
smaller than it, with SPUSTAT read throughout so the trace comparison checks every value
against the reference model; write data still draining after Stop; a 1DA8h write that
waits for the FIFO; the interrupt from a fill; and 1DA8h reading FFFFh. Five broken
variants fail it or `dma.S` and `cdrom_spu.S`: bit 10 never set, 1DA8h reading what was
written, read data kept after leaving mode 3, a 1DA8h write not waiting for the FIFO, and
the read request not waiting for a full FIFO.

<a id="gate-7"></a>

## Gate 7: Controller I/O

Goal: a real or emulated digital pad enumerates through `ps1_io`.

- [x] The SIO0 transfer protocol (attention, 8-bit shift, ack handshake)
      matches spec timing.
- [ ] The BIOS controller-scan routine reports the expected digital-pad ID.
- [ ] Memory-card presence/absence is reported correctly. Done in simulation, with the
      card itself (`make card_smoke`); no BIOS or game has used it, and it has not run on a board.
- [ ] A card's contents are kept on the SD card. Done in simulation for the XC7K325T image, one
      card in port 1 ([how](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/README.md#the-memory-card)):
      `make card_sim` and `make save_sim` there. Not run on the board.

Modules: `ps1_io`, `ps1_digital_pad`, `ps1_memory_card`.

`make io_smoke` (592 checks) runs `hvl/ps1_io_tb.sv`: both ports scanned as a game does it, with
every button alone and at random, the clock's timing, `/ACK`, an empty port, the memory card's
address, the FIFO, the interrupts and the reset bit. `sw/cpu/peripherals.S` checks the registers
from the CPU, with no byte sent. The ZedBoard demo reads two pads through the whole console in
simulation. No BIOS image has run on the core, so its scan routine is untested.

`make card_smoke` (about 28,400 checks on each of three seeds) runs `hvl/ps1_memory_card_tb.sv`:
`ps1_io` with a pad and a `ps1_memory_card` on each port, sharing the wires. A reference memory
gives every answer of reads, writes and the ID; the bench also checks when `/ACK` comes and how
long it lasts, the flag byte, bad sums and sectors, unknown commands, writes cut short, an empty
slot, a card pulled out in a read, a reset (one inside a sector's copy too), the sectors that
`o_wr` names, and the board's port. Both cards are compared whole
several times, so a write to a wrong place is seen. 30 of 31 planted faults were caught before
`o_wr` was added; the other changes nothing. Synthesized alone by Yosys the card takes about 210 LUTs and 32 RAMB36.

<a id="gate-8"></a>

## Gate 8: CD-ROM via SD card

Goal: `ps1_cdrom` makes an SD-hosted disc image indistinguishable from a
real disc to BIOS/game code.

- [x] The SD card SPI init sequence (CMD0/CMD8/ACMD41/CMD58) brings the
      card into data-transfer mode. The board does this, outside the drive:
      the TurboDuo's `tg16_sd_disc`, verified there on hardware.
- [x] Raw sector reads (2048 or 2340 bytes) are exposed through the
      INDEX-multiplexed register set as psx-spx describes.
- [x] `GetTD`/`GetTN`/`SeekL`/`ReadN` behave correctly against a BIN/CUE
      image's table of contents.
- [x] CD-DA sectors decode to PCM and reach `ps1_spu` via
      `o_cdda_l`/`o_cdda_r`.
- [ ] XA-ADPCM sectors are decoded and played. Done in simulation (every coding, checked
      output by output against `sw/tools/ps1_xa_ref.py`); not yet built or heard on the board.
- [x] The ZedBoard reads a disc image from a real SD card (the CD demo, 2026-12-16).
- [x] BIOS disc-detection screens ("no disc" / license check) behave
      correctly: on the ZedBoard (2026-12-16) the SCPH-5501 BIOS goes to its shell with no
      card, and with `Silent Hill` on the card shows the PlayStation logo and starts the
      game. In simulation its Test (19h 20h), GetStat and GetID got a PS1's answers.

Modules: `ps1_cdrom`, `ps1_spu`; `sw/tools/ps1_cd_image.py` makes the images.

### Checks

`make cdrom_smoke` (2782 checks) runs `hvl/ps1_cdrom_tb.sv`: the drive alone, its delays
shortened, against `ps1_cd_disc_model`, a disc of one data and three audio tracks whose every
byte follows from its position. It covers each command's answer and its errors, the interrupt
order and gap, both sector sizes and speeds, a CPU too slow for the disc, seeks, audio
samples and volumes, reports, autopause, the end of the disc and the door.

XA-ADPCM: every eighth data sector from 64 on is a real-time audio sector, channel 0 and 1
in turn, and channel 0's sectors cycle through the eight codings (mono or stereo, 37,800 or
18,900 Hz, 4- or 8-bit). The bench reads sectors 64-190 at double speed with the filter on
channel 0. It checks that INT1 comes for the data sectors only, that only channel 0 plays,
that every coding plays, that ADPBUSY is set while playing and cleared by Pause, and that
ADPCTL's mute silences the output. Each output played must be the next one the decoder
computed. The bench writes every decoder step to a log (resets, drops, sectors moved in,
outputs computed), and `sw/tools/ps1_xa_ref.py --check` then works out every output itself
and compares them: 26,761 outputs from 9 sectors, all equal. Its `--selftest` first checks its
own one-output-at-a-time engine against psx-spx's formulation (a whole sector decoded, then
resampled), on random sectors of each coding.

Six broken versions of the decoder each fail: a filter coefficient off by one, an 18,900 Hz
phase's taps one sample off, mono's right channel taken from the right ring and the 18,900 Hz
phase starting at 6 fail the model's check; the filter ignoring the channel and ADPCTL's mute
ignored fail the bench.

`make cdrom_system` runs `sw/cpu/cdrom_dma.S` on the whole console at the drive's real timing.
It reads three sectors through IRQ2 and DMA channel 3 and compares them, then starts an audio
track; 1000 samples from the SPU must be the track's, in order, none missing or repeated.

Each of 23 broken versions of `ps1_cdrom.sv`, each one change, fails `cdrom_smoke`. Among them: a
sector lost when it arrives on the clock its predecessor's INT1 goes out, a freed slot still in
use, no interrupt gap, swapped volumes, either clamp missing, autopause a sector late, the wrong
mode bit for real-time audio, and a command run while an interrupt is unacknowledged.

On the ZedBoard, `make cd_sim` runs a demo that reads its picture from a modelled SD card and
plays an audio track: every pixel on the VGA pins and every sample to the codec is the disc's.
On the board (2026-12-16) the demo showed the picture and played the track from a real SD card.

No BIOS has run against the drive, so the order and timing real firmware relies on are
untested beyond psx-spx's figures.

<a id="gate-9"></a>

## Gate 9: DMA controller

Goal: the DMA channels real games depend on for performance exist.

- [x] DMA2 (GPU), DMA3 (CDROM), DMA4 (SPU), and DMA6 (GPU ordering-table
      clear) implemented at minimum.
- [x] Chopping, GPU linked-list mode, and IRQ-on-complete match spec:
      chopping in SyncMode 0, the CPU running while channels wait for DREQ and between
      blocks, list nodes and chopping windows, and the slice interrupt mode; see below.
- [ ] A game relying on DMA-fed VRAM uploads (nearly all of them) renders
      correctly.

Modules: `ps1_dma`, `ps1_gpu`, `ps1_spu`, `ps1_cdrom`.

### Checks

`make system_trace` and `make ddr_trace` run `sw/cpu/dma.S`. `ps1_cpu_trace_tb`
has no DMA controller, so `cpu_trace` does not run it. The program polls CHCR bit 24
before it looks at a transfer's results. It covers:
- the register masks, DPCR's reset value, DICR's bits, flags and IRQ3;
- ordering-table clears, with and without their interrupt (and none without the
  master enable);
- an image to VRAM in two blocks;
- a linked list: a fill, an empty node reached through the 2 MB mirror, and a
  drawing-area command, ended by bit 23 alone;
- the image back from GPUREAD into RAM, started before its C0h command (the CPU runs
  and reads the channel busy), then queued behind a fill so the channel waits for
  the first VRAM word;
- four words into sound RAM and back;
- two channels started together by DPCR, in both priority orders and a tie;
- a channel that never gets DREQ: the CPU runs on and cancels it;
- chopping: 32 words to the GPU in windows of 4 with 128 CPU cycles between, the CPU
  reading MADR mid-transfer; and on channel 5 (no device) in windows of 2, which goes
  on with neither DREQ nor bit 28;
- the slice interrupt mode: 32 one-word blocks, with the flag seen while the channel is
  still busy.

The monitor writes a `B` record when a segment begins, a `D` record for each word or
halfword a device takes or gives, and a `C` record when a channel ends. The reference
model works out each transfer itself, applies it a segment and a word at a time at
these records' cycles (the benches' memories have random latency), and checks the
data, the registers the CPU reads mid-transfer, that a segment begins only where
another ends, and that no channel it knows was ready (forced, or ending at once) was
passed over for a lower-priority one. Nineteen of twenty deliberately broken
`ps1_dma` variants fail the program:
- a wrong ordering-table end marker;
- ties going to the lower channel;
- MADR not following SyncMode 1;
- an empty node read as one word;
- the SPU halfwords swapped;
- a flag set without the master enable;
- bit 28 left set;
- the block count not counting down;
- the list ending on bit 22;
- a channel ready without DREQ (the CPU waits through DREQ waits again);
- a chopping window that never ends, or one word too long;
- BCR kept, or MADR not updated, by chopping;
- a chopped transfer that does not go on after its CPU window;
- the CPU window ignored;
- no slice flag after a block;
- the bus kept after a block, or after a list node.

The twentieth, GPUREAD taken while a word is still being fetched, cannot show. DREQ
for a VRAM read rises as the GPU starts its three-cycle fetch, and the controller
needs at least four cycles to get from there to taking the word (and at least five
between words). The check stays in the RTL. Before the CPU could run during DREQ
waits, `dma.S` caught it.

<a id="gate-10"></a>

## Gate 10: Boots to the BIOS shell / a real disc's title screen

Goal: everything above composes into a machine that boots like a real PS1.

- [x] From cold reset, the BIOS reaches the memory-card/shell screen with
      no disc inserted (ZedBoard, 2026-12-16; the picture was wrapped by that build's 256 VRAM
      rows, and has not been looked at again since rev 1.23 has all 512).
- [x] With a disc image on the SD card, boot reaches the publisher logo →
      title screen sequence. `Silent Hill` (2026-12-16, with the MDEC) plays its opening
      film in colour and silent; since 2026-12-17 at its full 15 frames a second
      (`FEAT-087`, [PS1_FILM_SPEED_PLAN.md](PS1_FILM_SPEED_PLAN.md)). It then goes on to its
      3D scenes. With all 512 VRAM rows in the PS DDR (`FEAT-091`,
      [PS1_VRAM_512_PLAN.md](PS1_VRAM_512_PLAN.md)) the title screen is clean on the board and
      runs at a frame every vblank, and the 3D scenes are clean (rev 1.23, 2026-12-19; the game
      from the SD card since rev 1.25). How fast the 3D scenes run is `FEAT-091`'s open part.
- [ ] No manual intervention (register pokes, testbench forcing) is
      required after reset.

Modules: all.

<a id="gate-11"></a>

## Gate 11: Conformance test suites, bit-exact

Goal: pass the same automated test ROMs the wider PS1-reimplementation
community uses to catch subtle bugs.

- [ ] CPU, GTE, GPU, and SPU conformance test ROMs all report a 100% pass.
- [ ] A frame-by-frame trace comparison against a reference emulator (e.g.
      DuckStation) matches for a representative sample of homebrew test
      programs.

Modules: all.

<a id="gate-12"></a>

## Gate 12: Commercial compatibility & cycle accuracy ("perfection")

Goal: indistinguishable from real hardware across the commercial library.

- [ ] Correct NTSC (60 Hz) / PAL (50 Hz) video timing, including odd/even
      field interlace where used.
- [ ] GPU/GTE/CD-ROM busy-flag stall timing matches real hardware closely
      enough that timing-sensitive games (FMV sync, rhythm games) behave
      correctly.
- [ ] A broad sample of commercial titles boots and plays correctly, audio
      and video in sync, with no visible glitches attributable to the RTL
      rather than the disc image.
- [ ] A documented, closed list of any remaining known deviations from real
      hardware.

Modules: all.

---
