# PlayStation (PS1)

**Status:** CPU integration bring-up. Every sub-module (`ps1_cpu`,
`ps1_cpu_coprocessor_2` / GTE, `ps1_gpu`, `ps1_spu`, `ps1_ram`, `ps1_bios`,
`ps1_io`, `ps1_cdrom`, `ps1_irq`) has a real, lint-clean top-level port list and is
wired together on a shared system bus in `ps1.sv`. The CPU, main RAM, BIOS and
interrupt controller (`ps1_irq`) work; Gates 1 and 3 are complete. `ps1_cpu` now wraps the repository's
vendored [`aoR3000`](../../cpu/aor3000/README.md) core, a BSD-licensed,
little-endian R3000A implementation, with its [PS1 options](../../cpu/aor3000/README.md#ps1-options)
on: no TLB, no data cache, the R3000A load delay slot, and later HI/LO writes
replacing a running multiply or divide, and the cache-control register running the
instruction cache. `ps1_cpu` itself serves the 1 KB scratchpad without using the
external bus. `make cpu_smoke` verifies BIOS fetch,
integer arithmetic and logic, fixed and variable shifts, HI/LO multiply, R0
immutability, taken and not-taken branches, direct and register jump delay
slots, signed/unsigned sub-word RAM accesses, and CPU bus wait-state handling.
`make cpu_trace` (Gate 1) runs nineteen directed programs, 20 constrained-random and 10 GTE-mode random
programs on `ps1_cpu` and on an R3000A reference interpreter, and their instruction,
register-write and store traces must match; see [Gate 1 trace suite](#gate-1-trace-suite).
`make system_trace` (Gate 2) runs the same directed programs and 10 random ones on
the `ps1` top level, through its address decode, `ps1_ram`, and `ps1_bios` loaded
through `BIOS_FILE`; see [Gate 2 system trace](#gate-2-system-trace). Both include the
Gate 3 COP0, exception and interrupt programs; see [Gate 3 programs](#gate-3-programs).
The remaining peripherals still have no internal datapath/control logic — see
[Emulation Gates](#emulation-gates) below for the staged path forward.

`make memory_smoke` verifies the synchronous RAM and BIOS slave behavior:
RAM full-word and byte-lane writes round-trip with a one-cycle acknowledgement,
and a parameterized BIOS image returns known words. Board wrappers can provide
the BIOS image through the `ps1` module's `BIOS_FILE` parameter.

## Planned layout

Follows the same shape as the other consoles in this category (see
[`../CATEGORY.md`](../CATEGORY.md)):

- `hdl/` — board-independent core RTL; top-level module is `ps1`
  (`hdl/ps1.sv`)
- `hvl/` — testbenches
- `sw/` — ROM/BIOS tooling, test images (`sw/cpu/` holds the Gate 1 CPU programs,
  `sw/tools/` the reference interpreter, program generator and suite runner)
- `doc/` — design notes, block diagrams

## Reference specs (Sony PlayStation, SCPH-1000/1001)

| Sub-system | Specification |
|---|---|
| CPU | MIPS R3000A-compatible (LSI CoreWare CW33300) @ 33.8688 MHz |
| GPU | Custom 2D/3D rasterizer, 1 MB VRAM |
| SPU | 24-channel ADPCM, 512 KB sound RAM |
| Main RAM | 2 MB |
| BIOS | 512 KB mask ROM |
| CD-ROM | SD card disc image (SPI), in place of the Sony mechanism |
| I/O | 2x controller/memory-card ports, serial I/O |

Interface-level RTL exists for every sub-module under `hdl/`. CPU integer
execution currently comes from `aoR3000`, whose upstream project reports
instruction-by-instruction comparison against VMIPS. Its Avalon-MM master is
serialized onto the PS1 simple bus by `ps1_cpu`. Peripheral behavior (datapath
and control FSMs) has not been implemented yet. The CPU resets at virtual
`0xBFC00000`, which its MMU maps to the PS1 BIOS physical address `0x1FC00000`;
`ps1.sv` now names that MIPS reset-vector contract explicitly and binds BIOS
decode to the physical reset window.
Follow the `nes`/`sms`/`tg16` pattern for board integration: shared core
here, board-specific top wrappers and synthesis projects under
`iadtm_fpga/xilinx/<board>/ps1/`.

This has everything
https://psx.arthus.net/sdk/Psy-Q/DOCS/

## Emulation Gates

Perfection isn't reached in one jump. These are the sequential, checkable
gates from "the RTL compiles" to "plays commercial discs indistinguishably
from real hardware." Each gate lists its goal, exit criteria, and the
modules it exercises — don't skip ahead, since a gate that appears to pass
by luck (a game boots but audio is silently wrong, say) will resurface as a
regression at a later gate anyway.

### Gate 0 — Structural sketch (done)

Goal: every module in the system has a real port list, and the top level
wires them into one coherent, lint-clean design.

- [x] `ps1_cpu`, `ps1_cpu_coprocessor_2`, `ps1_gpu`, `ps1_spu`, `ps1_ram`,
      `ps1_bios`, `ps1_io`, `ps1_cdrom` each compile as standalone modules.
- [x] `ps1.sv` decodes the real PS1 address map and instantiates every
      sub-module.
- [x] `verilator --lint-only` reports zero errors (UNUSED/UNDRIVEN warnings
      are expected — module bodies are still empty).

Modules: all.

### Gate 1 — CPU instruction correctness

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
      random program). aoR3000 interlocks; `ps1_cpu` turns on its
      `LOAD_DELAY_SLOT` option.

Modules: `ps1_cpu`.

The prior `mips32_1` branch/flush blocker is retired by the aoR3000 pivot.
`ps1_cpu` serializes its Avalon-MM bursts into PS1 one-word bus accesses.

#### Gate 1 trace suite

`make cpu_trace` builds `hvl/ps1_cpu_trace_tb.sv` and runs
`sw/tools/run_cpu_trace.py`. For each program it runs the image on `ps1_cpu`, with
0 to `CPU_TRACE_WAIT_MAX` (default 3) random wait states on every bus transfer, and
on `sw/tools/ps1_mips_ref.py`, then compares four streams of events: each
instruction that leaves aoR3000's execute stage (PC and word), each register-file
write, each store on the bus (address, byte enables, data), and each exception taken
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
  cross-check belongs to Gate 11). It stops on what it does not model: the COP0 debug
  and TLB registers, undefined GTE opcodes, and the rest of kseg2.
- **Directed programs** (`sw/cpu/*.S`, built with `MIPS_CROSS`, default
  `mips-linux-gnu-`): `alu`, `shift`, `muldiv`, `branch`, `memory`, `hazards`,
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
  (kseg1) and main RAM (kseg0, through aoR3000's instruction cache). Data goes to a
  kseg0 window, a kseg1 window, a kuseg or kseg1 alias of the kseg0 window, and the
  scratchpad, and a few accesses use the cache-control register. `--no-hazards`
  restores the interlock-safe programs of the first version.
- **Results (2026-11-14).** All 29 programs match. A wider run also matched: seeds
  1-200 at 0, 3 and 8 maximum wait states (600 programs), and 20 programs of 20,000
  generated instructions each. Flipping one register value, dropping one register
  write, changing one store's byte enables or one instruction word, or removing the
  end-of-test store in an RTL trace each fails the comparison.

`ps1_cpu` sets four [aoR3000 options](../../cpu/aor3000/README.md#ps1-options) and adds
the scratchpad. Switching any one option back to the upstream value fails the
programs listed (seeds 1-10 and the directed set, 2026-11-14):

| Behavior | aoR3000 upstream | Option | Fails without it |
|---|---|---|---|
| The instruction after a load reads the old value | interlocks: reads the loaded value | `LOAD_DELAY_SLOT=1` | `load_delay`, `memory_map`, 10 of 10 random |
| A later MULT, DIV, MTHI or MTLO wins over a running operation (DuckStation; MIPS I leaves it undefined) | a running DIV overwrites HI/LO when it ends | `MULDIV_REPLACE=1` | `hilo_overlap`, 6 of 10 random |
| No data cache: kseg0, kseg1 and kuseg views agree | 2 KB kseg0 data cache, not updated by uncached stores | `DATA_CACHE_ENABLE=0` | `memory_map`, 5 of 10 random |
| No TLB: kuseg maps straight through, kseg2 is untranslated | kuseg and kseg2 go through the TLB | `TLB_ENABLE=0` | `memory_map`, 10 of 10 random |

Known differences that remain: the scratchpad also answers through kseg1, which on
the PS1 goes to the bus (the wrapper sees only physical addresses). (`MFC0`'s delay
slot came with Gate 3, and the cache-control register's instruction-cache control with
`BUG-046`; see [Gate 2](#gate-2--system-bus--memory-mapped-boot).)

### Gate 2 — System bus + memory-mapped boot

Goal: the CPU can fetch and execute real code out of `ps1_ram`/`ps1_bios`
over the shared system bus.

- [x] The wrapper explicitly adopts the MIPS reset-vector contract: the CPU
      fetches from virtual `0xBFC00000`, mapped to physical `0x1FC00000`, and
      BIOS decode is anchored at that physical reset window.
- [ ] `ps1_bios` holds a real BIOS image at the physical reset window.
- [x] Load/store byte-enables (`LB`/`LH`/`LW`/`SB`/`SH`/`SW`) round-trip
      correctly through `ps1_ram`: `make system_trace` runs every load and store
      form through `ps1.sv` and `ps1_ram`, and a lane bug in `ps1_ram` fails it.
- [x] Main RAM repeats four times through the first 8 MB, and every access gets an
      acknowledgement: `ps1.sv` decodes RAM up to `0x007FFFFF`, and an open-bus
      responder answers addresses no slave decodes and writes to the BIOS (reads
      `0xFFFFFFFF`, writes dropped). Before, such an access stalled the CPU for
      good. The PS1 raises a bus error for some of these regions (Gate 3).
- [x] The GPU, SPU, controller I/O and CD-ROM stubs answer their registers
      (`BUG-047`, closed 2026-11-15): each acknowledges every access a cycle later,
      reads 0, drops writes and holds its outputs inactive, interrupt lines low.
      Before, they drove nothing, so the first access to one stalled the CPU for
      good (`sw/cpu/peripherals.S` stalls on the old stubs). Their status bits come
      with Gates 5-8; see [Peripheral stubs](#peripheral-stubs).
- [x] Scratchpad reads/writes (internal to `ps1_cpu`) never appear on the
      external bus: `ps1_cpu` serves physical `0x1F800000`-`0x1F8003FF` from its
      own 1 KB block RAM (`sw/cpu/memory_map.S`; the trace bench reports any bus
      access there).
- [x] Data accesses are never cached: aoR3000's `DATA_CACHE_ENABLE=0`
      (`memory_map.S`: a kseg1 store is visible through kseg0 at once).
- [x] kuseg and kseg2 addresses are not translated: aoR3000's `TLB_ENABLE=0`, so the
      BIOS's kuseg I/O addresses (`0x1F801xxx`) map straight through. The kseg2
      cache-control register at `0xFFFE0130` lives in aoR3000 (`CACHE_CONTROL`).
- [x] The BIOS's instruction-cache flush works: with `SR.IsC` set and the
      cache-control register's tag-test bit set, a store invalidates the line it
      addresses and reaches no memory; bit 11 enables the cache; a write to the
      register takes effect for the next instruction, even with `SR.IsC` set
      (`sw/cpu/icache.S`; see [Instruction cache](#instruction-cache)).
- [x] The root counters at `0x1F801100` count, reset at their targets, raise
      IRQ4-6 and synchronize to the blanking signals (`hdl/ps1_timers.sv`,
      `sw/cpu/timers.S`, 2026-11-15); no gate named them before. The GPU timing they
      use comes from a bench port until Gate 5. See [Root counters](#root-counters).
- [x] `o_bus_ack` wait-stating is honored — a slave holding ack low stalls
      the CPU correctly; `make cpu_trace` runs every program with random wait
      states.

Modules: `ps1_cpu`, `ps1_ram`, `ps1_bios`, `ps1_timers`.

Implemented slice: `ps1_ram` now provides 2 MB word-addressed storage with
byte-lane writes, and `ps1_bios` provides a 512 KB read-only image with optional
`$readmemh` preload. The top-level `BIOS_FILE` parameter forwards a board image
to the BIOS block. `ps1.sv` explicitly ties BIOS decode to the canonical MIPS
reset-vector physical address, and `make cpu_smoke` exercises that boot path
with a directed ROM. The CPU smoke now holds `o_bus_ack` low on each transfer
before completing it, covering the wrapper's wait-state path. A real BIOS image
(it cannot be stored here) remains required to close this gate; booting one also needs
the status registers a BIOS polls (GPUSTAT's ready bits, for one), which Gates 5-8 give
the peripherals.

#### Instruction cache

The PS1's only cache holds instructions fetched through kuseg and kseg0 while bit 11 of
the cache-control register is set (it is clear at reset); code changed in memory keeps
running from the cache until its lines are invalidated. The BIOS flushes the cache by
setting `SR.IsC` and the register's tag-test bit (2) and storing to every line's
address: each such store invalidates its line and changes no memory. aoR3000's
`CACHE_CONTROL` option provides this (see its
[README](../../cpu/aor3000/README.md#ps1-options)); the reference interpreter models a
4 KB cache of 16-byte lines that fills only the word fetched, so it predicts a stale hit
only for code that has run.

`sw/cpu/icache.S` runs a two-line routine from kseg0 and changes it in memory between
calls: the cached copy keeps running; after a BIOS-style flush, with the register written
while isolated, the new code runs and the RAM under the flush loop is unchanged; after
invalidating only the second line, through the address of its third word, a call into
the middle of that line and a call from the top see that line fresh and the first line
stale; with the cache off, memory runs. Taking out the invalidation, invalidating one
word instead of the line, or ignoring the enable bit each fails it. Writing the register
through the bus (several cycles late) failed it until the register moved into aoR3000.

Differences that remain: aoR3000's cache is 2 KB of one-word entries, not 4 KB of
16-byte lines, so a tag-test store invalidates both lines that share its index (more
than the PS1 does, never less); with `SR.IsC` set and tag test clear, a store writes
the cache's data on the PS1 (DuckStation) and nothing in `ps1_cpu`; loads with `SR.IsC`
set are not modeled; and the register's scratchpad-enable bits are ignored.

#### Gate 2 system trace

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
states; `cpu_trace` covers those. On 2026-11-14 all 19 programs match; with
`ps1_ram`'s lane-2 write enable taken from lane 1, `memory` and five of five random
programs fail.

#### Peripheral stubs

Until Gates 5-8 give them registers, `ps1_gpu`, `ps1_spu`, `ps1_io` and `ps1_cdrom`
acknowledge every access a cycle later (the same registered acknowledgement as
`ps1_ram`), read 0 and drop writes. Their outputs hold inactive levels: interrupts,
DMA requests, video and audio low; the controller ports' command, clock and attention
lines and SIO1's transmit line high (idle); the SD card deselected with its clock low.
The reference interpreter and `ps1_cpu_trace_tb` treat the same windows the same way:
`0x1F801040`-`0x1F80105F`, `0x1F801800`-`0x1F801803`, `0x1F801810`, `0x1F801814` and
`0x1F801C00`-`0x1F801FFF`.

`sw/cpu/peripherals.S` (in `CPU_TRACE_TESTS`) makes the writes a BIOS makes early on to
each block (GP1 reset and display off, SPUCNT and volumes, the CD-ROM index and
interrupt flags, JOY_CTRL and SIO1 resets), then loads every access size from the
first and last register of each window through kseg1, kuseg and kseg0, from registers
preset to all ones, and checks each reads 0. On the stubs as they were, the system
bench stalls at its first GPU store (12 instructions in, 2,000,000 cycles). The trace
benches force the interrupt controller's source lines, so they cannot see the stubs'
interrupt outputs; `make top_lint`, now first in `make sim`, treats any undriven signal
under the top as an error, and failed with 38 of them on the old stubs.

The bus adaptation is still wrong for the byte-wide CD-ROM and the halfword SPU
(`BUG-048`): `ps1_cpu` issues word-aligned addresses with byte enables, so the
register offsets `ps1.sv` takes from the address's low bits are always 0, and their
data travels only in the low lanes. Nothing shows it while the stubs read 0.

#### Root counters

`hdl/ps1_timers.sv` holds the three 16-bit root counters at `0x1F801100 + 0x10*n`:
the count (+0), the mode (+4) and the target (+8), each in the low halfword (the upper
halfword and +0xC read 0). Timer 0 counts the system clock or the GPU's dot clock and
synchronizes to hblank, timer 1 counts the system clock or hblanks and synchronizes to
vblank, and timer 2 counts the system clock or a free-running system clock / 8. They
raise I_STAT bits 4-6. The rules follow psx-spx, and DuckStation (`timers.cpp`, read for
its behavior only) where psx-spx is silent; the module header states them edge by edge:

- A write to the count, or to the mode (which zeroes the count, sets bit 10 and
  re-arms one-shot mode), holds the new value for two cycles (psx-spx).
- Reaching the target with ZRET set: the count reads the target for one cycle, then
  0 for two, so the period is target + 2 (psx-spx's example: 0, 0, 1, 0, 0, 1 for
  target 1; DuckStation does the same). Wrapping past FFFFh shows 0 for one cycle.
- The FFFFh event comes with the step to 0. A target of 0 is reached by a mode write
  and by each wrap; ZRET does not apply to targets 0 and FFFFh (DuckStation).
- Pulse mode drops bit 10 for one cycle per interrupt; toggle mode inverts it, so
  I_STAT, which latches rising edges, sees every second event. One-shot mode allows
  one interrupt per mode write. Reading the mode clears bits 11 and 12.
- Sync modes for timers 0 and 1 as DuckStation has them: 0 pauses while the gate is
  high, 1 zeroes the count as it falls, 2 zeroes it as it rises and counts only while
  it is high, 3 counts only while it is high and clears bit 0 (free run) as it falls.
  Timer 2 stops in modes 0 and 3.
- External clocks count rising edges; holds are counted in system clock cycles for
  every source (DuckStation applies none to the dot clock, hblank or the /8 clock,
  and never shows the target with them).

A byte or halfword write merges into the low halfword; a write that enables only the
upper lanes is dropped. An access commits on its first cycle, so a read returns the
state before that edge; `ps1_irq` now commits its accesses the same way (before, an
I_STAT acknowledge applied on both cycles and could clear an interrupt latched in the
second). Until Gate 5 the top level ties the dot clock, hblank and vblank low; both
trace benches drive them from a port at `0x1F802108` (bit 0 hblank, bit 1 vblank,
bit 2 dot clock).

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

### Gate 3 — COP0 exceptions & interrupts

Goal: the exception/interrupt pipeline the BIOS relies on for nearly
everything (syscalls, IRQs, address errors) works.

- [x] COP0 register set (SR, CAUSE, EPC, BadVAddr) implemented with correct
      field semantics, plus PRId 2 and the MFC0 delay slot (`sw/cpu/cop0.S`). Four
      upstream aoR3000 departures from the R3000 are fixed (see
      [Gate 3 programs](#gate-3-programs)).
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
      (`sw/cpu/irq_controller.S`). The timers drive bits 4-6 since 2026-11-15
      ([Root counters](#root-counters)); VBLANK, DMA and lightpen have no source yet
      and are tied low.

Modules: `ps1_cpu`, `ps1_irq`.

#### Gate 3 programs

`make cpu_trace` and `make system_trace` run three more directed programs, which share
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

aoR3000's COP0 did not match in six places; all are fixed, and putting back any one of
the four that went in together fails at least one program:

| Behavior | Upstream aoR3000 | Fix |
|---|---|---|
| PRId | `0x00000230` | `PRID` option, `0x00000002` in `ps1_cpu` |
| MFC0 delay slot | none | part of `LOAD_DELAY_SLOT` |
| BadVAddr on AdEL/AdES | not loaded | loaded with the data address or PC |
| MTC0 to Cause | also wrote BD, CE and ExcCode | only IP0/IP1 |
| Cause.IP0/IP1 at exception entry | cleared | kept |
| Cause.BD and EPC in a delay slot | only after a taken branch | after any branch or jump |

Known differences that remain: Cause.ExcCode resets to 31 (DuckStation: 0; no test
reads it before an exception); COP0 keeps the TLB registers and lacks the R3000A debug
registers (r3, r5-r7, r9, r11); the REGIMM encodings other than BLTZ, BGEZ, BLTZAL and BGEZAL are reserved
instructions, where the R3000A decodes them as those four; and nothing raises bus
errors (IBE, DBE), since `ps1.sv`'s open-bus responder acknowledges every access.

### Gate 4 — GTE (COP2) bit-exact

Goal: every GTE instruction produces bit-identical results to real
hardware, including its documented overflow/saturation quirks.

- [x] All data/control registers (32 + 32) implemented per the COP2
      register map, with the CPU's COP2 transfers (MFC2, CFC2, MTC2, CTC2, LWC2,
      SWC2) reaching them (`sw/cpu/gte_regs.S`; see [GTE registers](#gte-registers)).
- [x] RTPS/RTPT, NCLIP, AVSZ3/4, and the rest of the GTE opcode set
      implemented: all 22 commands, MVMVA's bugged cv=2 translation included
      (`sw/cpu/gte_cmds.S`, `sw/cpu/gte_colour.S`; see [GTE commands](#gte-commands)).
      Bit-exactness is settled by the conformance ROM below.
- [ ] Passes a GTE conformance test ROM (e.g. Amidog's PSX GTE test)
      bit-exact.

Modules: `ps1_cpu_coprocessor_2`.

#### GTE registers

`ps1_cpu_coprocessor_2` holds the GTE's 32 data and 32 control registers with the
transfer rules psx-spx and DuckStation give: VZ0-2, IR0-3, RT33, L33, LB3, H, DQA, ZSF3
and ZSF4 are stored sign-extended from 16 bits (H, though unsigned, reads back
sign-extended, as on the hardware); OTZ and SZ0-3 zero-extended; a write to SXYP pushes
the SXY FIFO and a read returns SXY2; a write to IRGB sets IR1-3 to its 5-bit fields
times 0x80, and IRGB and ORGB read IR1-3 / 0x80 saturated to 0-31; LZCR reads LZCS's
count of leading sign bits; ORGB and LZCR ignore writes; FLAG keeps bits 30:12 and
reads bit 31 as the OR of bits 30:23 and 18:13. Reads are combinational, so an MFC2
returns its register in the cycle it asks. aoR3000's `COP2_ENABLE` option sends the
CPU's COP2 transfers there while `SR.CU2` is set; MFC2 and CFC2 have a load delay slot.
Vivado maps the register file to 1,907 flip-flops on an Artix-7.

`sw/cpu/gte_regs.S` writes and reads back registers of every kind, the SXY FIFO,
IRGB and ORGB with saturation, six LZCS values, FLAG's mask and error bit, the MFC2 and
CFC2 delay slots, LWC2 and SWC2 through the same rules, and the misaligned and CU2-clear
cases of LWC2 and SWC2. Random programs move random values through every GTE register.
An H stored unsigned, no SXYP push, the wrong FLAG summary bits, unsaturated ORGB, or
MFC2 without a delay slot each fails `gte_regs`; the last two also fail random programs.

GTE registers' reset values are undefined;
here they reset to 0, and LZCR then reads 32, where DuckStation reads 0 until LZCS is
written, so programs write LZCS first.

#### GTE commands

`ps1_cpu_coprocessor_2` runs all 22 GTE commands, following psx-spx:

- geometry: RTPS and RTPT (rotation, translation and perspective, with the hardware's
  UNR division and depth cueing), NCLIP, AVSZ3, AVSZ4, SQR, OP, and MVMVA with every
  matrix (including psx-spx's garbage matrix for mx=3), vector and translation,
  including the bugged far-colour translation (cv=2);
- colour and lighting: NCS, NCT, NCCS, NCCT, NCDS, NCDT, CC, CDP, DCPL, DPCS, DPCT,
  INTPL, GPF and GPL.

A command clears FLAG and keeps the GTE busy for the hardware's cycle count (RTPS 15,
RTPT 23, NCDT 44, ...) while it computes. RTPS and RTPT take three steps per vertex:
the matrix rows, the division, then screen X/Y and depth. The other commands run one
step per cycle from a short sequence of psx-spx's shared steps: light matrix times
V0-2; colour matrix times IR plus BK; colour times IR (`<< 4`); the depth cue toward FC
in two halves, the first saturating IR with lm=0; or GPF/GPL. A colour command then
pushes MAC >> 4, saturated to 0-255, with RGBC's CODE byte onto the colour FIFO. NCT,
NCCT, NCDT and DPCT repeat their sequence for three vertices, and DPCT reads the FIFO's
RGB0 afresh each time. aoR3000 holds any COP2 instruction in register fetch while the
GTE is busy. Vivado maps the GTE to 53 DSP48 slices, 2,056 flip-flops and 1,574 LUT6 on an Artix-7 (timing not checked;
the division chains three multipliers in a cycle).

Where psx-spx leaves room, the reference interpreter and the RTL make the same choices,
following DuckStation's `src/core/gte.cpp`:

- every MAC1-3 accumulation step is checked against 44 bits (FLAG 30-25) and wrapped to
  44 bits; MAC0 results against 32 bits; shifts are arithmetic;
- RTPS flags IR3 from MAC3 >> 12 with lm=0 but stores it with lm; SX2, SY2, IR0 and
  OTZ saturate the full product before truncation; RTPT does depth cueing for its last
  vertex only;
- a FIFO colour is MAC >> 4, where psx-spx says MAC / 16: the two differ only for a MAC
  of -15 to -1, which `>> 4` flags as saturated;
- MVMVA with cv=2 checks FC << 12 plus each row's first product against 44 bits and
  sets IR's saturation flag from it (with lm=0), then writes MAC and IR from the other
  two products alone. psx-spx gives that result but says only that some flags behave
  "as if the full operation would have been executed".

These are unconfirmed until a conformance ROM runs (Gate 4's last item).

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

On 2026-11-14 these matched too, with all 22 commands in the mix: 300 GTE programs on
`ps1_cpu` (100 each with up to 0, 3 and 7 wait states), 10 of 20,000 instructions, and
50 on the `ps1` top. Before cv=2 went in, 240 more GTE programs on `ps1_cpu`, 50 on the
`ps1` top and 100 constrained-random ones matched.

Random programs with interrupts do not issue GTE commands yet: on the hardware an
interrupt can land on a command, which then runs while EPC points at it and the BIOS
handler skips it; here the command is killed and runs again after `RFE`. Settling that
belongs with BIOS bring-up.

### Gate 5 — First pixel out

Goal: `ps1_gpu` accepts GP0/GP1 commands and produces a stable video
signal.

- [ ] GP0 command decode for at least flat-shaded polygons/rectangles and
      VRAM fill.
- [ ] GPUSTAT reflects real timing (ready-for-command, ready-for-DMA,
      display-enable bits).
- [ ] `o_vga_hsync`/`vsync`/`r`/`g`/`b` produce a locked, correctly-timed
      picture on real VGA hardware.
- [ ] The BIOS boot logo renders correctly — the traditional first visual
      milestone for any PS1 reimplementation.

Modules: `ps1_gpu`.

### Gate 6 — First sound out

Goal: `ps1_spu` generates audio the BIOS itself exercises before any game
does.

- [ ] Voice ADSR envelope and ADPCM decode implemented for at least one
      channel.
- [ ] The private 512 KB sound RAM read/write path is correct.
- [ ] The BIOS startup chime plays correctly on `o_aud_l`/`o_aud_r`.

Modules: `ps1_spu`.

### Gate 7 — Controller I/O

Goal: a real or emulated digital pad enumerates through `ps1_io`.

- [ ] The SIO0 transfer protocol (attention, 8-bit shift, ack handshake)
      matches spec timing.
- [ ] The BIOS controller-scan routine reports the expected digital-pad ID.
- [ ] Memory-card presence/absence is reported correctly (card emulation
      itself can land in a later gate).

Modules: `ps1_io`.

### Gate 8 — CD-ROM via SD card

Goal: `ps1_cdrom` makes an SD-hosted disc image indistinguishable from a
real disc to BIOS/game code.

- [ ] The SD card SPI init sequence (CMD0/CMD8/ACMD41/CMD58) brings the
      card into data-transfer mode.
- [ ] Raw sector reads (2352-byte or 2048-byte, matching the image's sector
      size) are exposed through the INDEX-multiplexed register set exactly
      as real CD-ROM firmware expects.
- [ ] `GetTD`/`GetTN`/`SeekL`/`ReadN` behave correctly against a BIN/CUE
      image's table of contents.
- [ ] CD-DA sectors decode to PCM and reach `ps1_spu` via
      `o_cdda_l`/`o_cdda_r`.
- [ ] BIOS disc-detection screens ("no disc" / license check) behave
      correctly.

Modules: `ps1_cdrom`, `ps1_spu`.

### Gate 9 — DMA controller

Goal: the DMA channels real games depend on for performance exist. There is
no `ps1_dma` unit yet — every peripheral's DMA port is currently tied off
in `ps1.sv`.

- [ ] DMA2 (GPU), DMA3 (CDROM), DMA4 (SPU), and DMA6 (GPU ordering-table
      clear) implemented at minimum.
- [ ] Chopping, GPU linked-list mode, and IRQ-on-complete match spec.
- [ ] A game relying on DMA-fed VRAM uploads (nearly all of them) renders
      correctly.

Modules: new `ps1_dma` (does not exist yet), `ps1_gpu`, `ps1_spu`,
`ps1_cdrom`.

### Gate 10 — Boots to the BIOS shell / a real disc's title screen

Goal: everything above composes into a machine that boots like a real PS1.

- [ ] From cold reset, the BIOS reaches the memory-card/shell screen with
      no disc inserted.
- [ ] With a disc image on the SD card, boot reaches the publisher logo →
      title screen sequence.
- [ ] No manual intervention (register pokes, testbench forcing) is
      required after reset.

Modules: all.

### Gate 11 — Conformance test suites, bit-exact

Goal: pass the same automated test ROMs the wider PS1-reimplementation
community uses to catch subtle bugs.

- [ ] CPU, GTE, GPU, and SPU conformance test ROMs all report a 100% pass.
- [ ] A frame-by-frame trace comparison against a reference emulator (e.g.
      DuckStation) matches for a representative sample of homebrew test
      programs.

Modules: all.

### Gate 12 — Commercial compatibility & cycle accuracy ("perfection")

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

## Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 1.14 | 2026-11-15 | _pending_ | **Root counters.** New `hdl/ps1_timers.sv`: timers 0-2 at `0x1F801100` (count, mode, target; system clock, dot clock, hblank or system clock / 8; ZRET with the target + 2 period, two-cycle holds after writes, FFFFh and target events, pulse/toggle and one-shot/repeat interrupts, read-cleared flags, all sync modes), per psx-spx with DuckStation's choices where it is silent. `ps1.sv` decodes it and wires IRQ4-6 to `ps1_irq`; the GPU timing inputs are tied low until Gate 5. `ps1_irq` commits each access on its first cycle (an I_STAT acknowledge used to apply twice). The trace monitor writes `T` (timed access) and `Q` (interrupt) cycle records; the reference interpreter models the counters edge by edge and steps them to those cycles, so every value read is checked exactly. Both benches drive the GPU timing lines from a port at `0x1F802108`; the system bench's monitor runs on the top level's synchronized reset. New `sw/cpu/timers.S`; 21 of 22 broken variants fail it (the 22nd is equivalent). `make sim`: `cpu_trace` 49/49, `system_trace` 34/34. Vivado: 167 flip-flops, 313 LUTs. | Timers |
| 1.13 | 2026-11-15 | _pending_ | **BUG-047 closed: the peripheral stubs answer (BUG-048 opened).** `ps1_gpu`, `ps1_spu`, `ps1_io` and `ps1_cdrom` acknowledge every access a cycle later, read 0, drop writes and hold every output inactive; before, the first access to any of them stalled the CPU for good, and their interrupt lines reached `ps1_cpu` undriven. New `sw/cpu/peripherals.S` (BIOS-style writes, then every access size at each window's ends through kseg1, kuseg and kseg0) stalls the system bench on the old stubs; the reference interpreter, `ps1_cpu_trace_tb` and the trace monitor know the four windows. `make top_lint` treats undriven signals as errors (38 on the old stubs) and now runs first in `make sim`. `make sim` passes: `cpu_trace` 48/48, `system_trace` 33/33. `BUG-048`: `ps1.sv` takes the CD-ROM's register offset and the SPU's halfword from address bits that are always 0, and steers their data through the low lanes only. The cv=2 IR-flag term in `ps1_cpu_coprocessor_2` keeps 32 bits (a lint warning; 30 more GTE programs match). | `BUG-047` |
| 1.12 | 2026-11-14 | _pending_ | **GTE colour and lighting commands; MVMVA's cv=2.** `ps1_cpu_coprocessor_2` runs NCS, NCT, NCCS, NCCT, NCDS, NCDT, CC, CDP, DCPL, DPCS, DPCT, INTPL, GPF and GPL as one-step-per-cycle sequences of psx-spx's shared steps (light matrix, colour matrix with BK, colour times IR, depth cue in two halves, GPF/GPL) with the colour FIFO push, and MVMVA's bugged far-colour translation the way DuckStation computes it; all 22 GTE commands now run. The reference interpreter models the same. New `gte_colour` program with hand-worked cases for all fourteen colour commands and a cv=2 case in `gte_cmds`; GTE random programs issue every command (cv=2 included) and read the colour FIFO. Fifteen broken variants each fail. `make cpu_trace` 47/47, `make system_trace` 32/32; with every command in the mix, 300 GTE programs at three wait settings and 10 long ones on `ps1_cpu` and 50 on the `ps1` top match (before cv=2, 290 more GTE and 100 random programs). Vivado maps the GTE to 53 DSP48s. | Gate 4 (opcode set) |
| 1.11 | 2026-11-14 | _pending_ | **GTE geometry commands.** `ps1_cpu_coprocessor_2` runs RTPS, RTPT (with the UNR division and depth cueing), NCLIP, AVSZ3, AVSZ4, SQR, OP and MVMVA per psx-spx, busy for the hardware cycle counts; aoR3000 holds COP2 instructions while the GTE is busy. The reference interpreter models the same commands. New `gte_cmds` program with hand-worked cases, and a GTE random mode in `ps1_cpu_random.py` (`--gte`, `CPU_TRACE_GTE_SEEDS`, `SYSTEM_TRACE_GTE_SEEDS`); six broken variants each fail. `make cpu_trace` 46/46, `make system_trace` 31/31; 600 random, 200 GTE and 20 long programs on `ps1_cpu` and 150 on the `ps1` top match. Vivado maps the GTE to 35 DSP48s. The colour and lighting commands are next. | Gate 4 (part) |
| 1.10 | 2026-11-14 | _pending_ | **Gate 4 begins: COP2 transfers and the GTE register file.** `ps1_cpu_coprocessor_2` holds the 32 data and 32 control registers with DuckStation's transfer rules (sign- and zero-extended halves, H read back sign-extended, the SXYP FIFO, IRGB/ORGB, LZCS/LZCR, FLAG). aoR3000's new `COP2_ENABLE` option sends MFC2/CFC2 (delayed), MTC2/CTC2, LWC2/SWC2 and commands to its new COP2 port while `SR.CU2` is set; `ps1_cpu` drives its COP2 ports from it, and the CPU trace bench now has a GTE too. The reference interpreter models the registers, and random programs set CU2 and move random values through them. New `gte_regs` program; five broken variants each fail it. `make cpu_trace` 35/35, `make system_trace` 25/25, 720 more random programs match; Vivado synthesizes `ps1_cpu` and the GTE register file (1,907 flip-flops). Commands are not implemented yet. | Gate 4 (register file) |
| 1.9 | 2026-11-14 | _pending_ | **BUG-046 closed: the BIOS's instruction-cache flush.** aoR3000's new `CACHE_CONTROL` option holds the cache-control register (`0xFFFE0130`) inside the core, written as the store executes (also with `SR.IsC` set) and output for `ps1_cpu` to read back; bit 11 enables the instruction cache, and with `SR.IsC` and tag test (bit 2) set a store invalidates the line it addresses, through 512 register valid bits. The reference interpreter models the PS1's 4 KB instruction cache, isolated stores and the register. New `icache` program (stale code until a flush, a BIOS-style flush leaving RAM alone, a single-line flush entered mid-line, the cache off); removing the invalidation, invalidating one word or ignoring the enable bit each fails it, and so did writing the register through the bus. `make cpu_trace` 34/34, `make system_trace` 24/24, 700 random programs match; Vivado synthesizes `ps1_cpu`. | `BUG-046` |
| 1.8 | 2026-11-14 | _pending_ | **Gate 3 complete: the interrupt controller.** New `hdl/ps1_irq.sv` (`I_STAT` at `0x1F801070` latches rising source edges and clears on written 0 bits, `I_MASK` at `0x1F801074`, the CPU interrupt is set while they share a bit; bits 11-31 read 0; sub-word writes keep the other lanes). `ps1.sv` decodes it and drives `i_irq` from it instead of ORing the peripherals' lines; VBLANK, DMA, timers and lightpen are tied low. Both trace benches put `ps1_irq` in front of the CPU and drive its sources from the `0x1F802104` port; the reference interpreter models the controller; the shared handler and the random programs acknowledge `I_STAT`. New `irq_controller` program; a level-triggered, lane-blind or unmasked variant of `ps1_irq` fails it. `make cpu_trace` 33/33, `make system_trace` 23/23; 620 random programs on `ps1_cpu` and 100 on the `ps1` top match. Vivado synthesizes `ps1_irq` (45 flip-flops). | Gate 3 |
| 1.7 | 2026-11-14 | _pending_ | **Gate 3: COP0, exceptions and interrupts checked against the reference model.** `sw/tools/ps1_mips_ref.py` models COP0 (SR, Cause, EPC, BadVAddr, PRId 2, MFC0 delayed, MTC0 masks, RFE) and every exception the PS1 takes without a GTE (Int, AdEL, AdES, Syscall, Break, RI, CpU, Ov), and the traces gain an `X` stream (code, BD, EPC, BadVAddr); the monitor no longer logs an instruction an exception kills in execute. Interrupts are replayed: the RTL runs first and the model takes each interrupt at the same instruction, checking it was pending and enabled. New directed programs `cop0`, `exceptions` and `interrupts` with a shared handler (`sw/cpu/ps1_cpu_exc.inc`); the benches drive `i_irq` from a port at `0x1F802104`. Random programs now raise interrupts too (9,196 across 600 programs, all matched), and the generator keeps values an interrupt could change out of branch decisions. aoR3000: `PRID` option, MFC0 in `LOAD_DELAY_SLOT`, and four R3000 fixes (BadVAddr on address errors, Cause write mask, IP0/IP1 kept on exception entry, Cause.BD and EPC after branches not taken). `make cpu_trace` 32/32, `make system_trace` 22/22. | Gate 3 (all but the interrupt controller) |
| 1.6 | 2026-11-14 | _pending_ | **Gate 2 system trace; open-bus responder; RAM mirrors (BUG-047 opened).** New `make system_trace`, part of `make sim`: `hvl/ps1_trace_tb.sv` runs the Gate 1 programs on the `ps1` top level, with each program loaded into `ps1_bios` through `BIOS_FILE` and main RAM preloaded into `ps1_ram`, and checks the trace against the reference interpreter; all 19 programs match, and a `ps1_ram` byte-lane bug fails `memory` and every random program. The trace logic moves to `hvl/ps1_cpu_trace_monitor.sv`, shared with `ps1_cpu_trace_tb`. `ps1.sv`: main RAM decodes up to `0x007FFFFF` (2 MB mirrored four times, as on the PS1), and an open-bus responder acknowledges any access no slave decodes, and writes to the BIOS, a cycle later (reads `0xFFFFFFFF`); before, any such access stalled the CPU for good. `memory_map.S` gains a RAM-mirror store and a kuseg read of the BIOS. `run_cpu_trace.py` gains `--bios-file` and `--label`. `BUG-047`: the GPU, SPU, I/O and CD-ROM stubs drive no outputs. | Gate 2: byte lanes through `ps1_ram` |
| 1.5 | 2026-11-14 | _pending_ | **The PS1's CPU, not an R3000 (BUG-044 and BUG-045 closed, BUG-046 opened).** aoR3000 gains four parameters, upstream behavior by default ([aoR3000 README](../../cpu/aor3000/README.md#ps1-options)); `ps1_cpu` sets `TLB_ENABLE=0` (kuseg, kseg0 and kseg1 map to `vaddr & 0x1FFFFFFF`, kseg2 untranslated), `DATA_CACHE_ENABLE=0`, `LOAD_DELAY_SLOT=1` (the instruction after a load reads the old value; LWL/LWR take the pending load; a second load cancels the first, as in DuckStation) and `MULDIV_REPLACE=1` (a later MULT, DIV, MTHI or MTLO wins over a running operation). `ps1_cpu` serves the 1 KB scratchpad (physical `0x1F800000`) from block RAM and stores the cache-control register (`0xFFFE0130`), neither on the external bus. The four `cpu_probe` programs become the graded `load_delay`, `hilo_overlap` and `memory_map` programs and `cpu_probe` is removed; the random generator now exercises load-delay reads (40-80 per program), overlapping HI/LO writes, a kuseg or kseg1 alias, the scratchpad and the cache-control register. `make cpu_trace`: 29 of 29 programs match, plus 620 random and 20 long programs in a wider run; turning any one option back off fails its directed program and 5-10 of 10 random programs. `hvl/ps1_cpu_tb.sv` now honors byte enables (the data cache had hidden that it wrote whole words) and stores each loaded value two instructions after its load. Vivado synthesizes `ps1_cpu` alone for the `xc7a35t` with no errors or critical warnings; the scratchpad takes four RAMB18. | `BUG-044`, `BUG-045`; Gate 1 complete |
| 1.4 | 2026-11-14 | _pending_ | **Gate 1 trace suite (FEAT-040; BUG-044 and BUG-045 opened).** New `make cpu_trace`, now part of `make sim`: `hvl/ps1_cpu_trace_tb.sv` runs a program on `ps1_cpu` with random bus wait states and writes the instructions leaving aoR3000's execute stage, its register-file writes and its bus stores; `sw/tools/ps1_mips_ref.py`, a new R3000A reference interpreter following DuckStation's rules, writes the same trace, and the two must match. Six self-checking directed programs (`sw/cpu/`: ALU, shifts, multiply/divide with the R3000A edge cases, every branch and jump form, every load/store form at every alignment through the cached and uncached windows, pipeline hazards) and 20 constrained-random programs from `sw/tools/ps1_cpu_random.py` all match, as do 620 more random programs in a wider run. New `make cpu_probe` runs four probes of PS1 CPU behavior; all four show aoR3000 differing: it interlocks loads instead of exposing the load delay slot, lets a running DIV overwrite a later MULT's HI/LO (`BUG-044`), caches kseg0 data, and maps kuseg through a TLB (`BUG-045`). Gate 1 is complete apart from the load delay slot. | Gate 1 (all but `BUG-044`) |
| 1.3 | 2026-11-01 | _pending_ | **ASIC preparation (VER-018).** `make librelane_prepare` now elaborates `ps1`: the Makefile sets `LIBRELANE_TOP := $(FPGA_SYNTH_TOP)`, adds `PS1_HDL_FILES` to the LibreLane source list (they stay out of `VERILOG_HDL_FILES`, which the smoke benches compile) and passes `--allow-use-before-declare` for the embedded aoR3000. Before, the target named the `ps1` top without its source and the repository aggregate counted the unit as passing with no top prepared. | `VER-018` (part) |
| 1.2 | 2026-10-25 | _pending_ | **File list in `inc/`.** The unit's file lists move from the Makefile to `inc/ps1_filelist.mk`, which includes the `aoR3000` core's list (its RTL now under `cpu/aor3000/hdl/`), so the unit meets the repository unit contract. `make sim` and `make top_lint` give the same results. | BUG-013 (part) |
| 1.1 | 2026-10-13 | `e235f1f6`, `37f72ad5`, `cdc4571e` | **FPGA synthesis; block-RAM main memory.** The Makefile gains the shared `xilinx_synth` / `altera_synth` targets with top `ps1`, built from the `aoR3000` sources and `hdl/*.sv`. `BIOS_FILE` is an untyped parameter in `ps1` and `ps1_bios`, because Quartus cannot pass a string-typed parameter to `$readmemh`. `ps1_ram` stores one byte-wide memory per lane and resets neither the memory nor its read register, so both tools map it to block RAM; `o_rdat` is no longer cleared by reset. Both tools complete synthesis: Vivado on the `xcku035`, which the Makefile selects because the main RAM needs 512 RAMB36 (520 of 540 block RAM tiles used), reporting the still-empty `ps1_gpu`, `ps1_spu`, `ps1_io` and `ps1_cdrom` as black boxes; Quartus with an empty netlist, since nothing reaches a top-level output yet. `make sim` passes. | _none_ |
| 1.0 | 2026-08-06 | `aoR3000` vendored | **Structural integration complete.** All PS1 sub-modules (`ps1_cpu`, `ps1_cpu_coprocessor_2`, `ps1_gpu`, `ps1_spu`, `ps1_ram`, `ps1_bios`, `ps1_io`, `ps1_cdrom`) wired together on shared system bus in `ps1.sv`. `ps1_cpu` wraps BSD-licensed aoR3000 R3000A core. Memory slaves (RAM/BIOS) provide read/write paths with parameterizable BIOS image load via `BIOS_FILE`. CPU smoke verifies BIOS fetch from reset vector, integer arithmetic/logic, shifts, multiply, R0 immutability, branches (taken/not-taken), JR/JALR delay slots, and signed/unsigned sub-word accesses. | Gate 0, Gate 1 (partial) |

---

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — CC BY 4.0
