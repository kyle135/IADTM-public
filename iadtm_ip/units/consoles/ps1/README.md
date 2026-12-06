# PlayStation (PS1)

**Status:** CPU integration bring-up. Every sub-module (`ps1_cpu`,
`ps1_cpu_coprocessor_2` / GTE, `ps1_gpu`, `ps1_spu`, `ps1_ram`, `ps1_bios`,
`ps1_io`, `ps1_cdrom`, `ps1_irq`, `ps1_dma`) has a real, lint-clean top-level port list and is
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
`make cpu_trace` (Gate 1) runs thirty-three directed programs, 20 constrained-random and 10 GTE-mode random
programs on `ps1_cpu` and on an R3000A reference interpreter, and their instruction,
register-write and store traces must match; see [Gate 1 trace suite](#gate-1-trace-suite).
`make system_trace` (Gate 2) runs the same directed programs and 10 random ones on
the `ps1` top level, through its address decode, `ps1_ram`, and `ps1_bios` loaded
through `BIOS_FILE`; see [Gate 2 system trace](#gate-2-system-trace). Both include the
Gate 3 COP0, exception and interrupt programs; see [Gate 3 programs](#gate-3-programs).
The interrupt controller, root counters and the GPU's display control and video timing
work; the GPU draws every GP0 primitive and shows the display area as 640 x 480 VGA, the SPU plays 24 ADPCM voices with reverb
and raises its sound RAM interrupt, the DMA controller moves words between main RAM and the GPU, SPU and CD-ROM and clears
ordering tables (chopping included, the CPU running between segments), the CD-ROM has only its command-free registers, and the controller I/O block is a stub — see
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
      with Gates 5-8; see [Peripheral registers](#peripheral-registers).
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
      `sw/cpu/timers.S`, 2026-11-15); no gate named them before. Since 2026-11-16 they
      count the GPU's video timing (`sw/cpu/gpu_timing.S`). See
      [Root counters](#root-counters).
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

#### Memories in external DDR

A board without room for the memories on chip builds `ps1` with `EXT_MEM = 1`: the
CPU's main RAM and BIOS accesses leave the top on `o_mem_*` (any latency; the CPU waits
for `i_mem_ack`), and `ps1_spu`'s sound RAM on `o_sram_*`, a port that holds each
request until `i_sram_rdy`. The SPU's sequencer waits for its RAM and a 1DA8h write is
acknowledged only once taken, so a slow RAM stretches a frame without changing a sample;
a frame still running when the next is due is lost and sets `o_spu_late`. `VRAM_ROWS`
passes to `ps1_gpu`.

`hdl/ps1_ddr.sv` serves both from one AXI3 master (64 bits), such as the Zynq's
`S_AXI_HP0` (`iadtm_fpga/xilinx/zedboard_xc7z020/hdl/zedboard_ps7_hp0.sv`): main RAM at
`0100_0000h`, the BIOS at `0120_0000h` and sound RAM at `0140_0000h`, one transaction at
a time, the SPU first. Each CPU access is one 8-byte beat. Sound RAM goes through a
direct-mapped cache of 256 lines of 16 bytes (one ADPCM block each), filled with a
two-beat burst; a hit is taken at once, writes go through to the DDR. The cached data is
four halfword-lane memories with one write port each, so synthesis puts them in
distributed RAM (as one 16-bit array with a four-halfword fill it was 45,000 LUTs). A non-OKAY
response or a timeout (the DDR not set up) sets `o_err`.

`make ddr_trace` (in `make sim`) builds `ps1_trace_tb` with `+define+PS1_DDR`: `ps1_ddr`
in front of `hvl/ps1_axi_mem_model.sv`, an AXI memory that waits a random 0-12 cycles
at every handshake, preloaded with the BIOS and RAM images. It runs the directed
programs except `timers` and `gpu_timing` (their self-checks count timer ticks against
spin loops sized for fast memory, and here every uncached BIOS fetch goes to the DDR)
and five random and two GTE programs, with the reference comparison, and stops on an AXI
error or an SPU frame overrun. Two broken `ps1_ddr` variants fail it: a cache hit
without the tag compare (`spu`) and a CPU write strobed into the wrong half of the beat
(`memory`).

The whole PS1 runs this way on the ZedBoard at 33.854 MHz
(`iadtm_fpga/xilinx/zedboard_xc7z020/ps1`): its memories in the PS DDR, VRAM cut to 256
rows, a demo program as the BIOS that draws and plays a tune through the ADAU1761 at
44.08 kHz. It meets timing, passes its simulation, and on the board (2026-12-06) shows
the picture and plays the tune.

#### Peripheral registers

Every peripheral acknowledges each access a cycle later (the same registered
acknowledgement as `ps1_ram`), and outputs not yet modeled hold inactive levels:
interrupts, DMA requests, video and audio low; the controller ports' command, clock
and attention lines and SIO1's transmit line high (idle); the SD card deselected with
its clock low. `ps1_gpu` (`0x1F801810`, `0x1F801814`) and `ps1_io`
(`0x1F801040`-`0x1F80105F`) are stubs until Gates 5 and 7: they read 0 and drop writes.

`ps1_cpu` issues word-aligned addresses with byte enables, so `ps1_spu`, `ps1_cdrom`
and `ps1_io` take the word address, the byte enables and the whole data bus and pick
their registers by lane (`BUG-048`, closed 2026-11-16). Before, `ps1.sv` took the
CD-ROM's register number and the SPU's halfword from address bits that are always 0
and passed data through the low lanes only, so registers 1-3 and every +2 halfword
were out of reach. Until Gates 6 and 8 the two blocks have the registers that need no
sound or commands:

- **SPU** (`0x1F801C00`-`0x1F801FFF`): since 2026-12-05 the voices of Gate 6 (see
  [SPU voices](#spu-voices)). Lanes 0-1 are the halfword at +0 and lanes 2-3 the one
  at +2, so a word access reaches two registers, as on the PS1. SPUSTAT (`0x1F801DAE`)
  is read only and reads SPUCNT's bits 5-0 (psx-spx: the current mode, applied "a bit
  delayed"; here at once) and the capture half in bit 11.
- **CD-ROM** (`0x1F801800`-`0x1F801803`, per psx-spx's I/O port list): the index
  (bits 0-1) and status (parameter FIFO empty and not full; nothing busy, no
  response, no data), the parameter FIFO's count (16 bytes, the bytes themselves
  dropped until commands read them), the interrupt enable (written at `.1802` index
  1, read at `.1803` index 0 and 2 with bits 5-7 set) and the interrupt flags (read
  at `.1803` index 1 and 3 with bits 5-7 set; a written 1 in bits 0-4 acknowledges and
  bit 6 empties the parameter FIFO). The response and data FIFOs read 0, and the
  command, request and audio volume registers take writes and do nothing yet. Each
  enabled lane is an access to that offset's register, every lane with the index from
  before the access.

The reference interpreter models the same registers, and `ps1_cpu_trace_tb` now
instantiates `ps1_spu` and `ps1_cdrom` as the top level does.

`sw/cpu/peripherals.S` makes the writes a BIOS makes early on to the GPU and the
controller ports (GP1 reset and display off, JOY_CTRL and SIO1 resets), then loads
every access size from the first and last register of each window through kseg1,
kuseg and kseg0, from registers preset to all ones, and checks each reads 0. On the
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
second). The GPU's video timing drives the dot clock, hblank and vblank (since
2026-11-16; see [Display control and video timing](#display-control-and-video-timing)).
Both trace benches can take the timers' three inputs over from a port at `0x1F802108`:
a word store with bit 3 set drives hblank (bit 0), vblank (bit 1) and the dot clock
(bit 2), and bit 3 clear hands them back; `timers.S` does so from its start.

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
      ([Root counters](#root-counters)); VBLANK since Gate 5, DMA (IRQ3) since Gate 9;
      lightpen has no source yet and is tied low.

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
  UNR division over four steps, one multiply each, inside the command's cycles, and
  depth cueing), NCLIP, AVSZ3, AVSZ4, SQR, OP, and MVMVA with every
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

- [x] GP0 command decode for at least flat-shaded polygons/rectangles and
      VRAM fill; every drawing command now works. VRAM fill, CPU-to-VRAM, VRAM-to-CPU and VRAM-to-VRAM copy work
      through a 16-word command FIFO (`sw/cpu/vram.S`, 2026-11-20), and so do flat
      rectangles with the draw offset, drawing area, mask bits and
      semi-transparency (`sw/cpu/rect.S`, 2026-11-20), and flat triangles and quads
      (`sw/cpu/tri.S`, `sw/cpu/tri_random.S`, 2026-11-20) and Gouraud-shaded ones
      with dithering (`sw/cpu/shade.S`, `sw/cpu/shade_random.S`, 2026-11-21);
      and textured rectangles (`sw/cpu/texrect.S`, 2026-11-21) and textured
      triangles and quads, flat or shaded (`sw/cpu/texpoly.S`,
      `sw/cpu/texpoly_random.S`, 2026-12-05) and lines and polylines, flat or
      shaded (`sw/cpu/lines.S`, `sw/cpu/lines_random.S`, 2026-12-05). See
      [VRAM and transfers](#vram-and-transfers), [Flat rectangles](#flat-rectangles),
      [Flat triangles](#flat-triangles), [Gouraud shading](#gouraud-shading),
      [Textured rectangles](#textured-rectangles),
      [Textured polygons](#textured-polygons) and [Lines](#lines).
- [ ] GPUSTAT reflects real timing (ready-for-command, ready-for-DMA,
      display-enable bits). The display-enable, interlace-field and odd-line bits
      do (2026-11-16), and the ready bits follow the FIFO and the executor
      (2026-11-20); drawing will add to how long the GPU stays busy.
- [x] The video timing (NTSC and PAL lines and frames, interlaced fields, hblank,
      vblank from GP1(07h), the dot clock by width) drives VBLANK (IRQ0) and the
      timers, and GP1 display control, the GP0 rendering attributes and GPU info
      behave as on a v2 GPU (`sw/cpu/gpu.S`, `sw/cpu/gpu_timing.S`, 2026-11-16). See
      [Display control and video timing](#display-control-and-video-timing).
- [x] `o_vga_hsync`/`vsync`/`r`/`g`/`b` produce a locked, correctly-timed
      picture on real VGA hardware: the ZedBoard GPU demo's scene on a monitor,
      matching the reference model's picture (2026-12-05; see
      [VGA scan-out](#vga-scan-out)).
- [ ] The BIOS boot logo renders correctly — the traditional first visual
      milestone for any PS1 reimplementation.

Modules: `ps1_gpu`.

#### Display control and video timing

`hdl/ps1_gpu.sv` has the GPU's control side; nothing is drawn or displayed yet. The
registers follow psx-spx and DuckStation's `gpu.cpp` (read for its behavior only) for
a v2 GPU:

- GP0 E1h-E6h set the rendering attributes: E1h bits 0-10 reach GPUSTAT 0-10 and bit
  11 GPUSTAT 15 (bits 12-13, the texture flips, are kept for drawing), E6h bits 0-1
  GPUSTAT 11-12. GP0 1Fh raises the GPU interrupt (GPUSTAT 24, I_STAT bit 1). Every
  other GP0 word is a one-word no-op until drawing exists.
- GP1 00h resets the registers (GPUSTAT 14802000h, display ranges 200h-C00h and
  10h-100h) but not the video timing, GPUREAD or 09h's VRAM-size bit; 02h
  acknowledges the interrupt; 03h-09h set the display enable, DMA direction, display
  start, horizontal and vertical ranges, display mode and VRAM size; 10h-1Fh latch GPU
  info into GPUREAD by bits 0-3 (2-5: the E2h-E5h values, 7: version 2, 8: 0; other
  indexes keep the latch). Other GP1 commands do nothing (DuckStation found 40h-FFh are
  not mirrors).
- GPUSTAT 25-28 read as an idle GPU's: ready for a command (26) and for DMA (28),
  nothing to send (27), and the DMA request (25) by direction (1 for FIFO and CPU-to-GP0).
  Bit 13 is the interlace field, or 1 with interlace off (psx-spx's v2 rule; a v0 GPU
  reads 0). Bit 31 is 0 in vblank, the field in 480i, and otherwise the parity of the
  VRAM row on display (display start Y + line - Y1).

The video timing runs on the system clock: each cycle adds 715909 (NTSC) or 709379
(PAL) to a remainder over 451584, giving one or two GPU ticks, which is 53.693175 or
53.203425 MHz over 33.8688 MHz. A scanline is 3413 (NTSC) or 3406 (PAL) ticks and a
frame 263 or 314 lines, one fewer in the odd interlaced field (psx-spx gives 262.5 and
312.5 per field; which field is short follows DuckStation). hblank covers ticks 0-487
and 3288 (NTSC) or 3300 (PAL) on, DuckStation's fixed positions (psx-spx gives none).
vblank starts on reaching GP1(07h)'s Y2 and ends on reaching Y1 (the start wins if they
are equal), so a Y2 past the frame stops vblank interrupts, as psx-spx notes. The dot
clock is the video clock / 10, 8, 5, 4 or 7 for 256, 320, 512, 640 and 368 pixels; a
GP1(08h) write restarts the dot. Three choices are this design's own: the timing runs
from power-up at line 16 (the first displayed line, outside vblank), so no VBLANK
interrupt is latched at reset; GP1(00h) leaves the timing running (DuckStation restarts
the frame); and the dot divider runs freely rather than restarting each line.

The GPU drives VBLANK (I_STAT bit 0 latches vblank's rise) and the timers' hblank,
vblank and dot clock. Both trace benches instantiate `ps1_gpu`, and the trace monitor
timestamps GPU accesses like the timers'; the reference interpreter steps its own model
of the GPU's timing together with its timers, so every GPUSTAT, GPUREAD and timer value
read is checked exactly. `sw/cpu/gpu.S` checks the registers: power-up and GP1(00h)
values, the E1h and E6h bits in GPUSTAT, GPU info for every index and every command
10h-1Fh, the display mode bits, display enable, DMA direction and request, the GPU
interrupt in GPUSTAT and I_STAT, and that GP1(05h)-(07h), (09h), unused GP1 commands and
an unused GP0 word leave GPUSTAT alone. `sw/cpu/gpu_timing.S` (about two frames, 1.2
million cycles) checks bit 31 alternating by line, timer 1 counting hblanks and timer 0
dots at every width, timer 0 synchronized to hblank, a VBLANK interrupt taken by the
CPU at a shortened Y2, timer 1 counting only in vblank, the interlace field changing at
the frame wrap, bit 31 as the field in 480i, Y1 = Y2, the odd field's missing line,
and PAL lines read through timer 0 zeroed at each hblank. Both pass on both benches and
at 0, 3 and 7 maximum wait states. All 18 broken variants (one tick per clock, NTSC
lines of 3412 ticks or frames of 262 lines, hblank a tick short, Y1 winning a tie, bit
31 set in vblank, bit 13 not forced, equal or unchanging fields, 320 pixels at /7, GPUREAD
cleared by reset, index 6 changing it, no DMA request for CPU-to-GP0, the dot not
restarted, E1h bit 12 in GPUSTAT 15, PAL lines of NTSC length, 11h not GPU info, timing
from line 0) fail one of them. Vivado synthesizes `ps1_gpu` (`xc7a35t`) to 232
flip-flops, 267 LUTs (52 LUT6) and 23 CARRY4 with no critical warnings; it trims the
display start X, horizontal range and VRAM-size registers until scan-out uses them.

#### VRAM and transfers

`hdl/ps1_vram.sv` is the 1 MB VRAM, 1024 x 512 16-bit pixels with one write port and one
synchronous read port, in its own module so a board can move it to external memory
(on chip it would add 256 RAMB36 to the 2 MB main RAM's 512, more than the `xcku035`
has; see `HW-020`). GP0 words now go through a 16-word FIFO (a word that finds it full
is dropped) to an executor that takes one word, or writes one pixel, per cycle:

- **02h fill**: x rounded down and the width up to 16 pixels, the height as given (0 fills
  nothing), the 24-bit colour cut to 15 bits with the mask bit clear; the drawing area
  and mask settings do not apply (DuckStation's rules).
- **A0h CPU-to-VRAM**: x, y, and the size (width 1-1024 and height 1-512, from the
  parameters minus one masked to 10 and 9 bits, plus one), then two pixels a word; with
  an odd pixel count the last word's second pixel is dropped.
- **C0h VRAM-to-CPU**: each GPUREAD read returns the next two pixels in raster order,
  waiting (no acknowledgement) until they are fetched; with an odd count the last
  word's second pixel is the next in raster order. GPUSTAT bit 27 is set until the
  last word is read.
- **80h VRAM-to-VRAM**: source, destination, size; two cycles a pixel, in raster order.

A0h and 80h set bit 15 when E6h bit 0 is set. E6h bit 1 (leave masked pixels alone) is
not applied yet: it needs a read before each write, which drawing will bring.
Rectangles wrap around VRAM. GPUSTAT bit 26 is idle (FIFO empty, nothing running), 28
ready for DMA (not filling, copying or sending, FIFO not full), and 25 by DMA direction
(FIFO: not full; CPU-to-GP0: bit 28; GPUREAD: bit 27). GP1 01h and 00h empty the FIFO
and stop the command. These cycle counts are this design's, not the PS1's: a real
fill, for one, runs at about two pixels per GPU clock. The reference interpreter
models the FIFO, the executor and VRAM at the same cycles, so every GPUSTAT and
GPUREAD value read is checked exactly. Drawing commands (20h-7Fh) are still one-word
no-ops, so their parameter words would be taken as commands.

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

#### Flat rectangles

GP0 60h-7Bh without the texture bit draw a rectangle in one colour: variable size
(width bits 0-9, height bits 16-24 of the third word; 0 draws nothing), 1 x 1, 8 x 8 or
16 x 16. The vertex plus the E5h draw offset is truncated to 11 signed bits, as
DuckStation does, and the rectangle is clipped to the drawing area, E3h to E4h
inclusive. Each pixel is read, then written: not at all if E6h bit 1 is set and the
pixel has bit 15, otherwise the colour (24-bit cut to 15) or, with command bit 1, the
colour blended over the pixel by E1h bits 5-6 (B/2 + F/2, B + F, B - F, B + F/4 on each
5-bit channel, clamped to 0-31), with bit 15 from E6h bit 0. Rectangles are never
dithered. Two cycles a pixel, this design's own figure. Polygons (20h-3Fh), lines
(40h-5Fh) and textured rectangles are not drawn yet but take their parameter words,
so the FIFO stays in step; a polyline runs to a 5xxx5xxx word where a vertex starts,
which for a shaded one is the vertex's colour word (as I read DuckStation; psx-spx
only gives 55555555h as the usual terminator).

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

#### Flat triangles

GP0 20h-23h draw a flat triangle and 28h-2Bh a flat quad, split into (v0, v1, v2) and
(v2, v1, v3) as DuckStation splits it (the order only matters for shading). Each vertex is its 11-bit signed x and y plus the E5h offset. A triangle
1024 or more pixels wide or 512 or more high is dropped, as is one of zero area; a
quad's halves are dropped separately. The coverage is DuckStation's: rows from the top
vertex's y up to, but not including, the bottom one's, and on each row the pixels from
ceil(left edge crossing) up to, but not including, ceil(right edge crossing). DuckStation
reaches that through 32.32 fixed-point edge steps with a small bias; since every
crossing is a fraction k/dy with dy at most 511, its rounding (under 2^-20 of a pixel)
never moves a pixel, so the RTL walks each edge exactly, an integer and a remainder over
dy from one small division per edge. Each row's span is clipped to the drawing area
and drawn like a rectangle row: read, then write, with the mask check, semi-transparency
and the mask bit. Flat polygons are not dithered (DuckStation dithers only shaded or
texture-blended ones). Not yet applied: the 480i rule that skips the rows of the field
on display when E1h bit 10 is clear, and vertices beyond the 11-bit range after the
offset (DuckStation wraps them). Cycle cost, this design's own: a cycle to prepare each
triangle, six to set up its edges (each edge's division takes two cycles, quotient bits
11-6 then 5-0, so no path is too long for 33.87 MHz on an XC7Z020), then per row a
cycle, two per pixel drawn and a cycle to step.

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

#### Gouraud shading

GP0 30h-33h and 38h-3Bh draw a triangle or quad with a colour at each vertex: the
command word carries vertex 0's, and each later vertex's colour word comes before its
position. Coverage is the flat rule. The colour follows DuckStation's rasterizer:

- The origin vertex is picked by x before the vertices are sorted by y: v1 if
  v1.x <= v0.x and v2.x > v1.x, v2 if v1.x <= v0.x and v2.x <= v1.x or if v2.x < v0.x,
  otherwise v0. The quad's second half keeps DuckStation's (v2, v1, v3) order, which
  decides this choice when two vertices tie.
- With det = (x1-x0)(y2-y1) - (x2-x1)(y1-y0) over the sorted vertices, each 8-bit
  channel's steps are dC/dx = (NX * 4096 / det, truncated toward zero) << 12 and
  dC/dy = (NY * 4096 / det) << 12, mod 2^32, with NX = (C1-C0)(y2-y1) - (C2-C1)(y1-y0)
  and NY = (x1-x0)(C2-C1) - (x2-x1)(C1-C0).
- At pixel (x, y) the channel is the top byte of C_tl * 2^24 + 2^23 + dC/dx (x - x_tl)
  + dC/dy (y - y_tl), mod 2^32. With E1h bit 9 set, the dither offset for (x & 3, y & 3)
  from the 4 x 4 matrix (-4 0 -3 1 / 2 -2 3 -1 / -3 1 -4 0 / 3 -1 2 -2, rows by y) is
  added before the value is shifted down 3 bits and clamped to 0-31; without it the
  value is just shifted.

The RTL divides the six steps on one restoring divider (33 cycles each, 198 per
triangle, this design's figure), sets each span's first colour with a multiply, and
adds dC/dx per pixel. The reference interpreter evaluates the closed form at every
pixel. `sw/cpu/shade.S` checks a red ramp of 4 per pixel by hand, the dither pattern of
a uniform quad against the matrix and the same quad undithered, dither clamping at 0
and 255, a four-colour semi-transparent quad, and tall triangles and a quad where two
vertices tie for the origin (the other choice moves the result by the truncation error
times their distance, so they are 300 rows apart). `sw/cpu/shade_random.S` draws 48 random
shaded triangles with random colours, dithering on every other one, and compares every
pixel. Both pass on both benches. All 12 broken variants (no half bias, dither axes
swapped, dithering always on, no clamp at 0, steps shifted by 11, floor division, the
origin always v0, a strict tie test, the old quad split, no per-pixel step, NY's sign,
the flat colour) fail them; the tie and quad-split variants were caught only once the
tied vertices were far apart.

#### Textured rectangles

GP0 64h-7Fh draw a textured rectangle: the command word's colour, the vertex, the UV
word (U in bits 0-7, V in 8-15, the CLUT in 16-31) and, for the variable size, the
size word. The rules are DuckStation's:

- The texture page is E1h's: x base bits 0-3 x 64, y base bit 4 x 256, colour mode
  bits 7-8 (0 4-bit CLUT, 1 8-bit CLUT, 2 and 3 15-bit direct). The CLUT is at x =
  bits 0-5 x 16, y = bits 6-14 of its word.
- At each pixel U = U0 + (x - x0) mod 256, or minus with E1h bit 12; V likewise with
  bit 13. Clipping does not move the texture. The E2h window then gives
  u' = (u & ~(mask x 8)) | ((offset & mask) x 8), and v' likewise.
- 4-bit texels are nibble u & 3 of the word at (page x + u/4, page y + v), 8-bit ones
  byte u & 1 of (page x + u/2, ...), each looked up in the CLUT; 15-bit texels are the
  word at ((page x + u) mod 1024, ...).
- A texel of 0000h is not drawn. Semi-transparency (command bit 1, E1h's mode) applies
  only to texels with bit 15 set. Unless the raw bit (command bit 0) is set, each
  channel is (texel x colour) >> 7, clamped to 31. Bit 15 is the texel's, ORed with
  E6h bit 0. Rectangles are never dithered.
- The CLUT goes through a 256-entry cache, reloaded (16 or 256 entries, a cycle each)
  only when the CLUT word changes or an 8-bit texture finds a 4-bit load, and emptied
  by GP0 01h and GP1 00h/01h; so a CLUT changed in VRAM under the same word is not seen
  until then. DuckStation does this, and psx-spx describes a CLUT cache too.

Each pixel takes three cycles: fetch the texel word; fetch the destination while the
CLUT entry is read; write. `sw/cpu/texrect.S` checks, against hand-worked values,
15-bit, 4-bit and 8-bit texels with a transparent one, modulation clamping one channel
and halving another, the window, the x flip, a rectangle clipped on the left, semi-
transparency only for texels with bit 15, the stale CLUT and its reload after GP0 01h,
and the mask bit on a 16 x 16 rectangle. It passes on both benches, and all 13 broken
variants (window or flip ignored, transparent texels drawn, blending every texel, a
shift of 6, raw modulated, the CLUT reloaded every time or kept past GP0 01h, the 8-bit
byte or 4-bit nibble order swapped, clipping not moving the texture, bit 15 cleared on
blending, the CLUT x not scaled) fail it. Writing it showed how easily a program can
overrun the 16-word FIFO behind a long command (words are then dropped); `rect.S` and
`texrect.S` now wait for idle after long commands.

#### Textured polygons

GP0 24h-27h, 2Ch-2Fh (flat) and 34h-37h, 3Ch-3Fh (shaded) draw a textured triangle or
quad: each corner's vertex is followed by a UV word (U in bits 0-7, V in 8-15), so a
shaded textured quad takes 11 parameter words. Coverage, the quad split and the
shading are as for untextured polygons. The rules are DuckStation's:

- The first UV word's upper half is the CLUT word; the second's is the texture page,
  written into E1h bits 0-8 and 11 (DuckStation's `POLYGON_TEXPAGE_MASK`), so it also
  shows in GPUSTAT. E1h bits 9-10 and the flips (12-13) are left alone. The page is
  taken as its word arrives, and a CLUT reload, if the cache misses, runs before the
  first triangle.
- U and V are interpolated exactly as the colours are: dT/dx and dT/dy from the same
  determinant, and the coordinate at a pixel is the top byte of T_tl * 2^24 + 2^23 +
  dT/dx (x - x_tl) + dT/dy (y - y_tl), mod 2^32. The flips do not apply to polygons;
  the E2h window does.
- Texels are fetched and looked up as for rectangles. Unless raw, each channel is
  ((texel x colour) >> 4, plus the dither offset when E1h bit 9 is set) >> 3,
  clamped to 0-31 (DuckStation's dither table indexed by the modulated value); with
  no dither this is the rectangles' (texel x colour) >> 7. The colour is the
  command's, or on a shaded polygon the interpolated one. Raw polygons are never
  dithered or modulated. A 0000h texel is not drawn, and semi-transparency (its mode
  from the page word) applies only to texels with bit 15.

The RTL divides only what a polygon needs on its restoring divider, 33 cycles each: U
and V (4 divisions), R, G and B (6), or all five (10), so untextured shaded polygons
keep their 198 cycles. Each span's first U and V are set with the colour's multiply
and stepped by dT/dx per pixel; each pixel takes the textured rectangles' three
cycles. `sw/cpu/texpoly.S` checks against hand-worked values: a raw 15-bit triangle
with E1h's flip, dither and another page set (u follows x, not flipped or dithered,
and GPUSTAT shows the new page with the dither bit kept, while a rectangle afterwards
still flips); a 4-bit CLUT triangle; modulation by 808080h with and without dithering;
shaded modulation of a red ramp; an 8-bit CLUT triangle; an 8 x 8 raw quad across its
two triangles; a shaded raw semi-transparent quad (12 words) whose page word sets the
blend mode; and the window. `sw/cpu/texpoly_random.S` draws 48 random textured
primitives (every command 24h-3Fh with the texture bit, random colour mode and blend
mode, random colours, UVs and vertices clipped by the drawing area, dithering on every
other one) over random texels and a random CLUT and compares every pixel. Both pass
on both benches. All 10 broken variants (no half bias on U and V, flips applied to
polygons, no dithering of textured polygons, the modulated value shifted by 7 before
the dither, the page not taken from the second UV word, the CLUT taken from it, the
wrong dy gradient for U and V, the command's colour on a shaded polygon, U and V not
stepped per pixel, the window ignored) fail one of them, and 8 fail `texpoly.S`.

#### Lines

GP0 40h-5Fh draw a line: the command word's colour, vertex 0, and vertex 1 (with its
colour word before it if shaded, 50h-5Fh). A polyline (48h-4Fh, 58h-5Fh) goes on a
vertex at a time, each segment from the last vertex to the new one, until a word with
(word & F000F000h) = 50005000h where a vertex (for a shaded polyline, its colour word)
would start; DuckStation tests it from the third vertex on. The rules are DuckStation's
`DrawLine`:

- Each end is its vertex plus the E5h offset, not truncated. A segment with |dx| >=
  1024 or |dy| >= 512 is not drawn (a polyline goes on to the next one).
- k = max(|dx|, |dy|), and k + 1 pixels are stepped. When x0 >= x1 and k > 0 the ends
  swap, vertical lines included, so they are drawn from the lower vertex up.
- x and y step by ((d << 32) + (k - 1)) / k for d > 0, ((d << 32) - (k - 1)) / k for
  d < 0 (truncated toward zero), from x0 + 1/2 - 1024/2^32 and y0 + 1/2, less
  1024/2^32 when dy < 0. Colours step by (d << 12) / k, truncated, with no such
  adjustment, from c0 + 1/2 (12 fraction bits). A flat line's colour is the command's.
- A pixel is at the integer parts of x and y (11 bits) and is drawn when inside the
  drawing area, with the rectangles' mask and semi-transparency rules. Lines are
  dithered whenever E1h bit 9 is set, flat or shaded (DuckStation sets the line
  command's dither flag from the draw mode alone; flat polygons are never dithered).

The RTL sets each segment up in a cycle, divides x and y (and R, G, B if shaded) on a
44-bit restoring divider (46 cycles each, this design's figure), then steps one pixel
a cycle and draws each pixel inside the area as a 1 x 1 rectangle (two more cycles).
While a polyline waits for its next vertex the GPU is not busy, so GPUSTAT's ready
bits let the CPU send it. The reference interpreter computes the same in 64-bit
integers. `sw/cpu/lines.S` checks against hand-worked values: both ends of a
horizontal line, the swap, a 45-degree diagonal, slope 1/2 down and up (the dy < 0
bias moves the up line's second pixel a row), a shaded ramp, a dithered flat line, a
semi-transparent line, a polyline followed by a one-pixel line, a shaded polyline
whose vertical segment swaps, |dx| = 1024 culled and 1023 drawn, clipping to the
drawing area, and a vertical shaded line whose swap changes a truncated colour.
`sw/cpu/lines_random.S` draws 48 random lines and polylines (every command 40h-5Fh,
two to five vertices, random blend mode and colours, dithering on every other one)
and compares every pixel. Both pass on both benches. Of 11 broken variants (no x
bias, the y bias always or never, no swap, swapping only when x0 > x1, colour steps
rounded like x and y, x and y steps truncated, k pixels instead of k + 1, flat lines
undithered, culling only above 1024, no colour half bias), 10 fail them; the eleventh
cannot draw differently, because k is held in 10 bits and a 1024-wide segment would
wrap to a single pixel outside the drawing area.

#### VGA scan-out

`hdl/ps1_gpu_scanout.sv` shows the display area on a VGA monitor rather than making the
PS1's NTSC or PAL signal: 640 x 480 at 60 Hz (800 x 525 clocks, both syncs active low)
on its own clock, `ps1_gpu`'s `i_vclk` (25 MHz or 25.175 MHz). It reads VRAM through a
second port of `ps1_vram`, on that clock.

- The width comes from GP1(08h): 256, 320, 368, 512 or 640. Widths up to 368 are shown
  at two VGA pixels a VRAM pixel, the others at one. The picture is centred and cut to
  640. 240-line modes repeat each line; 480-line interlace shows 480 rows one to one.
- Pixel (display x + column, display y + row) from GP1(05h), wrapping at 1024 x 512. Each
  5-bit channel goes out as 8 bits (c << 3 | c >> 2). 24-bit colour mode is shown as
  15-bit pixels.
- Black outside the picture, in blanking, and while GP1(03h) has the display off.
- The display registers cross from the GPU clock through two flip-flops. The scan-out
  takes a new set once a frame, after the last visible line.

`ps1_gpu`'s `VRAM_ROWS` parameter (default 512) gives `ps1_vram` fewer rows for a board
that cannot hold 1 MB on chip; rows then wrap. The ZedBoard GPU demo
([`iadtm_fpga/xilinx/zedboard_xc7z020/ps1_gpu`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/ps1_gpu/README.md))
uses 256 rows. It plays a command ROM into the GPU with no CPU and shows the result.
Its `make sim` captures one VGA frame from the RTL and compares all 307,200 pixels with
the picture the reference model's GPU draws from the same ROM; they match. On the board
(2026-12-05) the monitor shows the same picture. The trace
benches clock `i_vclk` from the system clock; `make sim` still passes (`cpu_trace`
63/63, `system_trace` 48/48).

### Gate 6 — First sound out

Goal: `ps1_spu` generates audio the BIOS itself exercises before any game
does.

- [x] Voice ADSR envelope and ADPCM decode implemented for at least one
      channel: all 24 voices, with interpolation, volumes, noise and pitch
      modulation (2026-12-05; see [SPU voices](#spu-voices)).
- [x] The private 512 KB sound RAM read/write path is correct: written through
      1DA6h/1DA8h, read by the voices, written by the capture buffers, written and
      read by DMA channel 4 (2026-12-06, [Gate 9](#gate-9--dma-controller)).
- [x] Reverb and the sound RAM interrupt (SPU DMA is done): 2026-12-06, see
      [Reverb and the interrupt](#reverb-and-the-interrupt).
- [ ] The BIOS startup chime plays correctly on `o_aud_l`/`o_aud_r`.

Modules: `ps1_spu`, `ps1_spu_ram`.

#### SPU voices

`hdl/ps1_spu.sv` follows DuckStation's SPU (`src/core/spu.cpp`) for the voices and the
mix, with the 4-point Gaussian table from psx-spx (`hdl/ps1_spu_gauss.hex`, embedded in
the RTL; every group of four entries sums to 7F7Fh-7F81h as psx-spx says). Sound RAM
is `hdl/ps1_spu_ram.sv`, its own module so a board can put it in external memory.

- **Frames.** One stereo sample every 768 clocks. A frame starts at the edge that ends
  cycle 767 of each period (counted from 0 out of reset; in the trace's edge numbering,
  which starts at 1, edges 768, 1536 and so on), after any register access committed
  at that edge. A sequencer computes it in a few hundred clocks (about 20 a sounding
  voice); register accesses wait for it, so the CPU only ever sees whole frames and
  the reference model can compute a frame in one step. `o_aud_valid` pulses with the
  sample when it is done.
- **Voices**, 0 to 23 in turn; an off voice is skipped and gives the next voice's
  pitch modulation 0. After a key on, four silent frames: the first clears the
  voice's ENDX bit, the first three check the first block's loop-start flag. Then
  ADPCM: shift above 12 as 9, filters 0-4 (5-15 as 0), each term `>> 6` separately,
  clamped to 16 bits; loop start sets the repeat address (unless +0Eh was written
  since the key on), loop end sets ENDX and jumps to it, and without repeat turns the
  voice off (not a noise voice). Samples are decoded as the pitch counter reaches them,
  at most four a frame, not a block at a time as DuckStation does; the result is the
  same unless sound RAM changes under a playing block. Interpolation sums the four
  products `>> 14`, then `>> 1`. The sample (or the noise level) times the ADSR
  volume `>> 15`, then times each side's volume `>> 15`.
- **Envelopes.** ADSR and swept volumes use DuckStation's envelope: step 7 - (rate &
  3), shifted by 11 - rate / 4 below rate 44, the counter increment 8000h shifted by
  rate / 4 - 11 from rate 48; exponential decrease scales the step by the level,
  exponential increase above 6000h slows by 4 (or 2 for rates 40-43). Attack to
  7FFFh, decay to (sustain level + 1) x 800h, sustain until key off, release to 0 and
  off. Pitch modulation multiplies the step by (the previous voice's volume + 8000h)
  `>> 15`; the step is at most 3FFFh.
- **Mix.** The voices' sum is zeroed unless SPUCNT bit 14 is set; noise (psx-spx's
  16-bit generator, period 20000h >> shift, steps of 4-7) steps once a frame after
  the voices; CD audio is added when SPUCNT bit 0 is set; the sum is clamped, scaled
  by the main volume and truncated. Then the main volumes' envelopes tick, the capture
  buffers are written (CD left and right, voices 1 and 3) and the position steps by
  2; key off and key on, latched from 1D88h-1D8Eh, are applied when the new position
  has bit 1 clear.
- **Registers.** Voices' ADSR volume and repeat address, KON, KOFF, ENDX, SPUSTAT, the
  current main volume and the voices' current volumes read their live values; every
  other halfword reads back what was last written. A write acts on the bytes written
  with the other byte as 0, while the stored halfword keeps the unwritten byte.
  1DA6h sets the transfer address (x 8) and each 1DA8h write stores a halfword there
  and steps it by 2; DMA channel 4 writes or reads a halfword there at a time (while no
  frame is being computed) and steps it the same way. SPUSTAT bit 7 is SPUCNT bit 5,
  bits 8 and 9 are transfer modes 2 (DMA write) and 3 (DMA read), which are also the
  DMA requests. Clearing SPUCNT bit 15 turns every voice off.
- **Not done:** CPU transfer reads, SPUSTAT's busy bit and external audio. An off voice
  never runs, so it reads no sound RAM and raises no interrupt (on the PS1 every voice
  reads all the time).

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

#### Reverb and the interrupt

Reverb follows psx-spx's formula and its order of buffer accesses. psx-spx leaves
some points open, and for those `ps1_spu` and the reference model share these choices:
- **Input.** The EON voices' left and right contributions (zero while SPUCNT bit 14
  mutes the voices), plus CD audio when SPUCNT bits 0 and 2 are both set, clamped.
- **Rate.** One side a frame: left on even frames, right on odd ones, each at 22.05
  kHz. The buffer address steps by a halfword after the right side, and goes back to
  the start (ESA x 8) at the top of sound RAM. Writing ESA sets it.
- **Resampling.** psx-spx's 39-tap filter. Down to 22.05 kHz: the side's last 39
  inputs, `>> 15`. Up to 44.1 kHz: on the side's own frame, its outputs through the
  even taps, `>> 14`; on the other frame, its output of nine samples ago (the centre
  tap, 4000h).
- **Addresses.** The buffer address plus the register x 4 halfwords, wrapped into the
  buffer by one subtraction; "- 2" is one halfword back, wrapping below the start.
- **Arithmetic.** Every product is `>> 15`; values written to the buffer are clamped.
  With SPUCNT bit 7 clear, writes become reads and nothing is stored; the output still
  comes from what is read.
- **Mix.** Each side's output times its output volume (1D84h, 1D86h) is added before
  the clamp and the main volume.
- **Not done.** vIIR = -8000h is not treated specially (psx-spx says the stored value
  comes out negated).

The interrupt (IRQ9):
- **Hit.** Any sound RAM access in the 8-byte unit at 1DA4h while SPUCNT bits 15 and
  6 are set: the voices' header and data reads, capture writes (only while RAM_CTRL
  bits 3-2 are not both 0, as psx-spx says), reverb reads and writes, 1DA8h writes, and
  DMA writes and reads.
- **When.** A hit during a frame raises the flag at the next frame's start, so the
  reference model can still compute a frame in one step. A transfer raises it at once.
- **Flag.** SPUSTAT bit 6 and `o_irq`; clearing SPUCNT bit 6 clears it.

Each frame now takes about 90 clocks more: 14 buffer accesses and 41 filter taps.
Behind `ps1_ddr`, each buffer access is a DDR transaction outside the ADPCM cache, so
reverb with many voices may overrun a frame (`o_late`).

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

`sw/cpu/dma.S` checks a DMA write and a DMA read that hit the address.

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

Goal: the DMA channels real games depend on for performance exist.

- [x] DMA2 (GPU), DMA3 (CDROM), DMA4 (SPU), and DMA6 (GPU ordering-table
      clear) implemented at minimum (2026-12-06; DMA3 has no sector data until
      Gate 8).
- [x] Chopping, GPU linked-list mode, and IRQ-on-complete match spec (2026-12-06):
      chopping in SyncMode 0, the CPU running while channels wait for DREQ and between
      blocks, list nodes and chopping windows, and the slice interrupt mode; see below.
- [ ] A game relying on DMA-fed VRAM uploads (nearly all of them) renders
      correctly.

Modules: `ps1_dma`, `ps1_gpu`, `ps1_spu`, `ps1_cdrom`.

#### DMA controller

`hdl/ps1_dma.sv` follows psx-spx's DMA chapter. Its registers are at
`0x1F801080`-`0x1F8010FF`: MADR, BCR and CHCR for each of the seven channels, DPCR
(reset `07654321h`) and DICR. CHCR keeps only the bits psx-spx lists (`71770703h`;
channel 6 keeps bits 24, 28 and 30 and reads bit 1 as 1). DICR's flags are
write-1-to-clear, and bit 31 is bit 15 or (bit 23 and any flag). F8h and FCh read
psx-spx's constants.

- **Running.** A channel runs while CHCR bit 24 and its DPCR enable are set, and is
  ready when it can move data: its DREQ or CHCR bit 28 is set, it is continuing a
  chopped transfer whose CPU window is over, or it ends at once. The controller takes
  the bus from the CPU between two of the CPU's accesses, runs one segment (a SyncMode
  0 transfer or chopping window, a SyncMode 1 block, a list node) and gives the bus
  back, so the CPU gets at least one access between segments and runs freely while no
  channel is ready. Of the ready channels, the lowest DPCR priority runs first, and
  among equal priorities the higher channel number. `ps1.sv` muxes the system bus:
  while `ps1_dma` owns it, the slaves see its main RAM accesses and the CPU's access
  waits unseen.
- **Sync modes.**
  - SyncMode 0: BCR[15:0] words after DREQ or CHCR bit 28; MADR and BCR stay as they
    are. With chopping (CHCR bit 8) it moves 1 << CHCR[18:16] words at a time and
    leaves the bus for 1 << CHCR[22:20] cycles after each window; MADR follows the
    transfer and BCR[15:0] counts down to 0 (psx-spx). A chopped transfer goes on
    after its CPU window without DREQ or bit 28.
  - SyncMode 1: BCR[31:16] blocks of BCR[15:0] words, each after DREQ; MADR and the
    block count follow the transfer.
  - SyncMode 2: the GPU's linked list. A header at MADR gives the word count (bits
    31-24) and the next node (bits 23-0), until a next node with bit 23 set; MADR
    ends holding that marker.
  - Bit 28 is cleared when a transfer begins and bit 24 when it ends. Steps are +4 or
    -4 (CHCR bit 1), always +4 in a list. Addresses wrap at 2 MB.
- **Channel 6** writes, downward from MADR, the address of the word below each entry,
  and `00FFFFFFh` into the last.
- **End of a transfer.** A channel sets its DICR flag if its enable and DICR bit 23
  are set. With its DICR bit 0-6 set (the slice interrupt mode) it also sets the flag
  after each SyncMode 1 block and each list node. IRQ3 latches the rise of bit 31.
- **Devices.**
  - GPU (`ps1_gpu`'s new DMA port): DREQ is GPUSTAT 25. A word goes into the GP0
    FIFO when it has room; GPUREAD is taken when no VRAM word is being fetched.
  - SPU: DREQ is the transfer mode in SPUCNT. Each word is two halfwords, low first,
    through the transfer address.
  - CD-ROM: `ps1_cdrom`'s DMA port, which has no data yet.
  - Channels 0, 1 and 5 have no device: they never raise DREQ, drop writes and read
    0.
- **Timing.** Each RAM access takes a request cycle and then waits for the
  acknowledgement, like the CPU's; with `ps1_ram` a word costs four or five cycles
  rather than the PS1's one. Behind `ps1_ddr` every word is a DDR transaction.
- **Not done.**
  - The bus error flag is never set.
  - On the PS1 the CPU also keeps running during a segment while it touches only its
    cache, scratchpad and coprocessors; here its next bus access waits, and the
    instruction cache's misses are bus accesses too.
  - CHCR bit 29 (pause) and DPCR's CPU priority are stored only; chopping in SyncModes
    1 and 2 is ignored.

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
| 1.30 | 2026-12-06 | `2d355fc7` | **Reverb and the sound RAM interrupt.** `ps1_spu` runs psx-spx's reverb after the voices: the EON voices (muted with the others) and CD audio in, one side a frame through the 39-tap filter down to 22.05 kHz, the buffer accesses in psx-spx's order (14 a side, wrapped into the buffer from ESA), back up to 44.1 kHz, and each side's output times 1D84h/1D86h into the mix; with SPUCNT bit 7 clear the writes become reads. IRQ9: any sound RAM access in the 8-byte unit at IRQA while SPUCNT bits 15 and 6 are set (voices, counted capture writes, reverb, 1DA8h, DMA) sets SPUSTAT bit 6 and `o_irq`, at the next frame's start for frame accesses and at once for transfers; clearing SPUCNT bit 6 acknowledges. Choices psx-spx leaves open are listed under Gate 6. The reference interpreter models the same, and both trace benches wire IRQ9 into I_STAT. New `sw/cpu/spu_reverb.S`; `sw/cpu/dma.S` adds a DMA write and read that hit IRQA. All 25 broken `ps1_spu` variants fail them (a first buffer layout hid three: covered writes, the 16-byte unit and the ESA write). A frame takes about 90 clocks more. `make sim`: `cpu_trace` 66/66, `system_trace` 52/52, `ddr_trace` 42/42. | Gate 6 (reverb, IRQ9) |
| 1.29 | 2026-12-06 | `0053ca5c` | **DMA: chopping, and the CPU between segments.** `ps1_dma` picks only a ready channel (DREQ, bit 28, a chopped transfer whose CPU window is over, or one that ends at once) and gives the bus back after each SyncMode 1 block, list node and chopping window, so the CPU runs while channels wait for DREQ and gets an access between segments. SyncMode 0 chopping (CHCR bit 8: windows of 1 << CHCR[18:16] words, 1 << CHCR[22:20] CPU cycles after each; MADR follows and BCR counts to 0, per psx-spx) and the slice interrupt mode (DICR bits 0-6: a flag after each block and node) work. The monitor adds a `B` record when a segment begins; the reference interpreter keeps a transfer per channel, applies it a segment at a time, checks that segments do not overlap, and no longer runs transfers to their end before the CPU's next access. `sw/cpu/dma.S` polls CHCR before it checks results, and adds a channel started before its DREQ, a list the CPU runs beside, a channel that never gets DREQ, chopping on the GPU and on channel 5, and the slice mode; nineteen of twenty broken `ps1_dma` variants fail it (the twentieth cannot show at this timing). The ZedBoard build: 26,591 LUTs, setup slack 2.62 ns. `make sim`: `cpu_trace` 65/65, `system_trace` 51/51, `ddr_trace` 41/41. | Gate 9 (all but a game) |
| 1.28 | 2026-12-06 | `b17f09d3` | **The DMA controller.** New `hdl/ps1_dma.sv` (psx-spx): the registers of channels 0-6, DPCR and DICR with IRQ3; SyncModes 0, 1 and 2 (the GPU's linked list); channel 6's ordering-table clear; priorities by DPCR. It takes the bus from the CPU between accesses and keeps it while a channel can run; `ps1.sv` muxes the system bus. `ps1_gpu` gains a DMA port (FIFO push, GPUREAD, GPUSTAT 25 as DREQ); `ps1_spu` gains DMA writes and reads of sound RAM through the transfer address, and SPUSTAT bits 7-9 (`sw/cpu/cdrom_spu.S` now expects them). The monitor writes `D` (a device transfer) and `C` (a channel's end) records; the reference interpreter's new `Dma` works out each transfer and checks it at those edges. New `sw/cpu/dma.S` (system and DDR benches), which all ten broken `ps1_dma` variants fail. Chopping and the slice interrupt are stored only; the CPU waits through DREQ waits. The ZedBoard build: 26,391 LUTs, setup slack 2.19 ns. `make sim`: `cpu_trace` 65/65, `system_trace` 51/51, `ddr_trace` 41/41. | Gate 9 (part) |
| 1.27 | 2026-12-06 | `07f3a8f8` | **The whole PS1 on the ZedBoard, at 33.854 MHz.** New board build `iadtm_fpga/xilinx/zedboard_xc7z020/ps1`: `ps1` with `EXT_MEM`, `ps1_ddr` on the PS's HP0 port, VRAM at 256 rows, the codec at 44.08 kHz (exactly 2/3 of the PS1 clock), and a demo program as the BIOS; its bench runs the whole top against a random-latency DDR model. For timing, the GPU's edge-slope division takes two cycles (six edge-setup cycles a triangle, mirrored in `ps1_mips_ref.py`) and the GTE's UNR division four steps inside RTPS/RTPT's cycle counts; `ps1_ddr`'s cache data moved to four lane memories (distributed RAM); `ps1_spu` computes its volume-sweep settings into wires (Vivado selects no bits of a function call). `sw/cpu/gte_cmds.S` adds four RTPS divides that need the UNR rounding, which no test reached before. `ps1_ddr` gains `o_dbg`, its first AXI error for the board's LEDs. On the board the demo shows its picture and plays its tune. `make sim`: `cpu_trace` 65/65, `system_trace` 50/50, `ddr_trace` 40/40. | Gate 6 (part) |
| 1.26 | 2026-12-05 | `c200fb79` | **Memories in external DDR.** `ps1` gains `EXT_MEM` (main RAM, BIOS and sound RAM leave the top on `o_mem_*` and `o_sram_*`) and `VRAM_ROWS`; `ps1_spu` gains `EXT_RAM`, a sound RAM port that waits for its RAM, and `o_late`. New `ps1_ddr` serves them from one AXI3 master with a 256-line cache of ADPCM blocks for the SPU; `make ddr_trace` runs the trace programs (all but `timers` and `gpu_timing`) through it and a random-latency AXI memory, and catches two broken variants. `make sim`: `cpu_trace` 65/65, `system_trace` 50/50, `ddr_trace` 40/40. | Gate 6 (part) |
| 1.25 | 2026-12-05 | `69567698` | **SPU voices.** `ps1_spu` plays all 24 voices without reverb, one stereo sample every 768 clocks: ADPCM decode (shift above 12 as 9, filters 0-4), Gaussian interpolation (psx-spx's table, `hdl/ps1_spu_gauss.hex`), DuckStation's ADSR and swept-volume envelopes, pitch modulation, psx-spx's noise, the four-frame key-on delay, loop start/end/repeat and ENDX, mute, CD volume, the main volume and the capture buffers; key on/off applied every other frame. Sound RAM is the new `ps1_spu_ram` (512 KB, its own module for boards with external memory), written through 1DA6h/1DA8h. A sequencer computes each frame in a few hundred clocks while register accesses wait. The trace benches log every sample (`A`) and the end-of-test cycle (`E`), and the reference interpreter's new `Spu` must make the same samples; `sw/cpu/spu.S` and `sw/cpu/spu_random.S` catch all 18 broken variants tried. `make sim`: `cpu_trace` 65/65, `system_trace` 50/50. | Gate 6 (part) |
| 1.24 | 2026-12-05 | `0c342c20` | **VGA scan-out.** New `ps1_gpu_scanout`: 640 x 480 at 60 Hz on `ps1_gpu`'s new `i_vclk`, showing the display area at the GP1(08h) width (doubled up to 368, centred; 240-line modes line-doubled), black while the display is off, the display registers synchronised and taken once a frame. `ps1_vram` gains a scan-out read port and `ROWS` (`ps1_gpu`'s `VRAM_ROWS`). The ZedBoard GPU demo (`iadtm_fpga/xilinx/zedboard_xc7z020/ps1_gpu`, 256 VRAM rows, a command ROM and no CPU) matches the reference model's picture on all 307,200 pixels of a simulated VGA frame, and the monitor shows it on the board. `make sim`: `cpu_trace` 63/63, `system_trace` 48/48. | Gate 5 (part) |
| 1.23 | 2026-12-05 | `e894dba6` | **Lines.** `ps1_gpu` draws GP0 40h-5Fh with DuckStation's `DrawLine`: offset added untruncated, |dx| >= 1024 or |dy| >= 512 culled, k + 1 pixels, the ends swapped when x0 >= x1, x and y in 11.32 stepped by (d << 32 +/- (k - 1)) / k with the 2^-22 biases, colours by (d << 12) / k truncated, dithering whenever E1h bit 9 is set; polylines a vertex at a time to the 5xxx5xxx terminator. The FIFO-skipping logic for undrawn commands is gone. The reference interpreter models the same. New `sw/cpu/lines.S` and `sw/cpu/lines_random.S`; 10 of 11 broken variants fail them (the 11th cannot differ). `make sim`: `cpu_trace` 63/63, `system_trace` 48/48. | Gate 5 (GP0 drawing complete) |
| 1.22 | 2026-12-05 | `08838931` | **Textured polygons.** `ps1_gpu` draws GP0 24h-27h, 2Ch-2Fh, 34h-37h and 3Ch-3Fh: the CLUT from the first UV word, the texture page (E1h bits 0-8 and 11) from the second, U and V interpolated as the Gouraud colours are (four more divisions), no flips, the window, and modulation ((texel x colour) >> 4 plus the dither offset) >> 3 with the interpolated colour when shaded. Parameters become an 11-word array. The reference interpreter models the same. New `sw/cpu/texpoly.S` and `sw/cpu/texpoly_random.S`; all 10 broken variants fail them. `run_cpu_trace.py` builds the directed programs with binutils alone where there is no cross gcc. `make sim`: `cpu_trace` 61/61, `system_trace` 46/46. | Gate 5 (part) |
| 1.21 | 2026-11-21 | `f787abd8` | **Textured rectangles.** `ps1_gpu` draws GP0 64h-7Fh: E1h's texture page and flips, the E2h window, 4-bit and 8-bit CLUT texels through a 256-entry CLUT cache with DuckStation's reload rule, 15-bit direct texels, transparent 0000h texels, per-texel semi-transparency and (texel x colour) >> 7 modulation. The reference interpreter models the same, cache included. New `sw/cpu/texrect.S`; all 13 broken variants fail it. `rect.S` waits for idle after its textured rectangle, which is drawn now. `make sim`: `cpu_trace` 59/59, `system_trace` 44/44. | Gate 5 (part) |
| 1.20 | 2026-11-21 | `525038fc` | **Gouraud shading.** `ps1_gpu` draws GP0 30h-33h and 38h-3Bh with DuckStation's colour rule (origin vertex by x, steps of (N * 4096 / det) << 12 from a shared restoring divider, the half-LSB bias, the 4 x 4 dither when E1h bit 9 is set) and splits quads as (v0, v1, v2), (v2, v1, v3). The reference interpreter evaluates the colour in closed form per pixel. New `sw/cpu/shade.S` and `sw/cpu/shade_random.S`; all 12 broken variants fail them. `make sim`: `cpu_trace` 58/58, `system_trace` 43/43. | Gate 5 (part) |
| 1.19 | 2026-11-20 | `5990e9c8` | **Flat triangles and quads.** `ps1_gpu` draws GP0 20h-23h and 28h-2Bh with DuckStation's coverage (rows top-inclusive and bottom-exclusive, spans from ceil of the left crossing to ceil of the right), exact integer edge walkers, culling at 1024 x 512 and zero area, drawing-area clipping, mask bits and semi-transparency. The reference interpreter computes the spans from exact fractions. New `sw/cpu/tri.S` and `sw/cpu/tri_random.S` (48 random triangles, every pixel compared); 12 of 13 broken variants fail them (the 13th is equivalent). `make sim`: `cpu_trace` 56/56, `system_trace` 41/41. | Gate 5 (part) |
| 1.18 | 2026-11-20 | `5990e9c8` | **Flat rectangles.** `ps1_gpu` draws GP0 60h-7Bh (untextured; variable, 1x1, 8x8, 16x16) with the draw offset, drawing-area clipping, mask check and set, and the four semi-transparency modes, reading each pixel before writing it; polygons, lines and textured rectangles take their parameter words without drawing. The reference interpreter models them at the same cycles. New `sw/cpu/rect.S`; all 17 broken variants fail it. `make sim`: `cpu_trace` 54/54, `system_trace` 39/39. | Gate 5 (part) |
| 1.17 | 2026-11-20 | `5990e9c8` | **VRAM and the GP0 FIFO: fill, CPU-to-VRAM, VRAM-to-CPU, copy.** New `hdl/ps1_vram.sv` (1 MB, one write and one read port). `ps1_gpu` puts GP0 through a 16-word FIFO and an executor (one word or pixel per cycle) running 02h, A0h, C0h (GPUREAD waits for each fetched word) and 80h, with the mask bit from E6h; GPUSTAT 25-28 now follow the FIFO and executor, and GP1(01h) empties them. The reference interpreter models the FIFO, executor and VRAM cycle for cycle. New `sw/cpu/vram.S`; 13 of 14 broken variants fail it (the 14th is invisible to the CPU). `make sim`: `cpu_trace` 53/53, `system_trace` 38/38. | Gate 5 (part) |
| 1.16 | 2026-11-16 | `5990e9c8` | **Gate 5 begins: GPU display control and video timing.** `ps1_gpu` gets GP0 E1h-E6h and 1Fh, GP1 00h-09h and GPU info (10h-1Fh), GPUSTAT for an idle v2 GPU, and the video timing (715909/451584 or 709379/451584 GPU ticks per system clock, 3413/3406 ticks per line, 263/314 lines with a shorter odd interlaced field, fixed hblank, vblank from GP1(07h), the dot clock by width). It drives VBLANK (IRQ0) and the timers' hblank, vblank and dot clock; the benches' port at `0x1F802108` takes the timers' inputs over only with bit 3 set. Both benches instantiate `ps1_gpu`, the monitor timestamps GPU accesses, and the reference interpreter steps a GPU timing model with its timers. New `sw/cpu/gpu.S` and `sw/cpu/gpu_timing.S` (about two frames); `peripherals.S` keeps only the controller I/O stub. All 18 broken variants fail them. `make sim`: `cpu_trace` 52/52, `system_trace` 37/37. Vivado: 232 flip-flops, 267 LUTs. | Gate 5 (part) |
| 1.15 | 2026-11-16 | `5990e9c8` | **BUG-048 closed: sub-word peripherals take the byte enables; first CD-ROM and SPU registers.** `ps1_spu`, `ps1_cdrom` and `ps1_io` take the CPU's word address, byte enables and 32-bit data and pick registers by lane; `ps1.sv` no longer derives offsets from address bits that are always 0. `ps1_spu` gets a 512-halfword register file with SPUSTAT following SPUCNT's mode; `ps1_cdrom` gets index/status, the parameter FIFO count, interrupt enable and flags (no commands yet). The reference interpreter models both, and `ps1_cpu_trace_tb` instantiates them. New `sw/cpu/cdrom_spu.S`; `peripherals.S` keeps the GPU and I/O stubs. The old adaptation, and 6 of 7 broken register variants, fail it (the 7th is equivalent). `make sim`: `cpu_trace` 50/50, `system_trace` 35/35. | `BUG-048` |
| 1.14 | 2026-11-15 | `bfe3bba2` | **Root counters.** New `hdl/ps1_timers.sv`: timers 0-2 at `0x1F801100` (count, mode, target; system clock, dot clock, hblank or system clock / 8; ZRET with the target + 2 period, two-cycle holds after writes, FFFFh and target events, pulse/toggle and one-shot/repeat interrupts, read-cleared flags, all sync modes), per psx-spx with DuckStation's choices where it is silent. `ps1.sv` decodes it and wires IRQ4-6 to `ps1_irq`; the GPU timing inputs are tied low until Gate 5. `ps1_irq` commits each access on its first cycle (an I_STAT acknowledge used to apply twice). The trace monitor writes `T` (timed access) and `Q` (interrupt) cycle records; the reference interpreter models the counters edge by edge and steps them to those cycles, so every value read is checked exactly. Both benches drive the GPU timing lines from a port at `0x1F802108`; the system bench's monitor runs on the top level's synchronized reset. New `sw/cpu/timers.S`; 21 of 22 broken variants fail it (the 22nd is equivalent). `make sim`: `cpu_trace` 49/49, `system_trace` 34/34. Vivado: 167 flip-flops, 313 LUTs. | Timers |
| 1.13 | 2026-11-15 | `bfe3bba2` | **BUG-047 closed: the peripheral stubs answer (BUG-048 opened).** `ps1_gpu`, `ps1_spu`, `ps1_io` and `ps1_cdrom` acknowledge every access a cycle later, read 0, drop writes and hold every output inactive; before, the first access to any of them stalled the CPU for good, and their interrupt lines reached `ps1_cpu` undriven. New `sw/cpu/peripherals.S` (BIOS-style writes, then every access size at each window's ends through kseg1, kuseg and kseg0) stalls the system bench on the old stubs; the reference interpreter, `ps1_cpu_trace_tb` and the trace monitor know the four windows. `make top_lint` treats undriven signals as errors (38 on the old stubs) and now runs first in `make sim`. `make sim` passes: `cpu_trace` 48/48, `system_trace` 33/33. `BUG-048`: `ps1.sv` takes the CD-ROM's register offset and the SPU's halfword from address bits that are always 0, and steers their data through the low lanes only. The cv=2 IR-flag term in `ps1_cpu_coprocessor_2` keeps 32 bits (a lint warning; 30 more GTE programs match). | `BUG-047` |
| 1.12 | 2026-11-14 | `bfe3bba2` | **GTE colour and lighting commands; MVMVA's cv=2.** `ps1_cpu_coprocessor_2` runs NCS, NCT, NCCS, NCCT, NCDS, NCDT, CC, CDP, DCPL, DPCS, DPCT, INTPL, GPF and GPL as one-step-per-cycle sequences of psx-spx's shared steps (light matrix, colour matrix with BK, colour times IR, depth cue in two halves, GPF/GPL) with the colour FIFO push, and MVMVA's bugged far-colour translation the way DuckStation computes it; all 22 GTE commands now run. The reference interpreter models the same. New `gte_colour` program with hand-worked cases for all fourteen colour commands and a cv=2 case in `gte_cmds`; GTE random programs issue every command (cv=2 included) and read the colour FIFO. Fifteen broken variants each fail. `make cpu_trace` 47/47, `make system_trace` 32/32; with every command in the mix, 300 GTE programs at three wait settings and 10 long ones on `ps1_cpu` and 50 on the `ps1` top match (before cv=2, 290 more GTE and 100 random programs). Vivado maps the GTE to 53 DSP48s. | Gate 4 (opcode set) |
| 1.11 | 2026-11-14 | `bfe3bba2` | **GTE geometry commands.** `ps1_cpu_coprocessor_2` runs RTPS, RTPT (with the UNR division and depth cueing), NCLIP, AVSZ3, AVSZ4, SQR, OP and MVMVA per psx-spx, busy for the hardware cycle counts; aoR3000 holds COP2 instructions while the GTE is busy. The reference interpreter models the same commands. New `gte_cmds` program with hand-worked cases, and a GTE random mode in `ps1_cpu_random.py` (`--gte`, `CPU_TRACE_GTE_SEEDS`, `SYSTEM_TRACE_GTE_SEEDS`); six broken variants each fail. `make cpu_trace` 46/46, `make system_trace` 31/31; 600 random, 200 GTE and 20 long programs on `ps1_cpu` and 150 on the `ps1` top match. Vivado maps the GTE to 35 DSP48s. The colour and lighting commands are next. | Gate 4 (part) |
| 1.10 | 2026-11-14 | `bfe3bba2` | **Gate 4 begins: COP2 transfers and the GTE register file.** `ps1_cpu_coprocessor_2` holds the 32 data and 32 control registers with DuckStation's transfer rules (sign- and zero-extended halves, H read back sign-extended, the SXYP FIFO, IRGB/ORGB, LZCS/LZCR, FLAG). aoR3000's new `COP2_ENABLE` option sends MFC2/CFC2 (delayed), MTC2/CTC2, LWC2/SWC2 and commands to its new COP2 port while `SR.CU2` is set; `ps1_cpu` drives its COP2 ports from it, and the CPU trace bench now has a GTE too. The reference interpreter models the registers, and random programs set CU2 and move random values through them. New `gte_regs` program; five broken variants each fail it. `make cpu_trace` 35/35, `make system_trace` 25/25, 720 more random programs match; Vivado synthesizes `ps1_cpu` and the GTE register file (1,907 flip-flops). Commands are not implemented yet. | Gate 4 (register file) |
| 1.9 | 2026-11-14 | `bfe3bba2` | **BUG-046 closed: the BIOS's instruction-cache flush.** aoR3000's new `CACHE_CONTROL` option holds the cache-control register (`0xFFFE0130`) inside the core, written as the store executes (also with `SR.IsC` set) and output for `ps1_cpu` to read back; bit 11 enables the instruction cache, and with `SR.IsC` and tag test (bit 2) set a store invalidates the line it addresses, through 512 register valid bits. The reference interpreter models the PS1's 4 KB instruction cache, isolated stores and the register. New `icache` program (stale code until a flush, a BIOS-style flush leaving RAM alone, a single-line flush entered mid-line, the cache off); removing the invalidation, invalidating one word or ignoring the enable bit each fails it, and so did writing the register through the bus. `make cpu_trace` 34/34, `make system_trace` 24/24, 700 random programs match; Vivado synthesizes `ps1_cpu`. | `BUG-046` |
| 1.8 | 2026-11-14 | `bfe3bba2` | **Gate 3 complete: the interrupt controller.** New `hdl/ps1_irq.sv` (`I_STAT` at `0x1F801070` latches rising source edges and clears on written 0 bits, `I_MASK` at `0x1F801074`, the CPU interrupt is set while they share a bit; bits 11-31 read 0; sub-word writes keep the other lanes). `ps1.sv` decodes it and drives `i_irq` from it instead of ORing the peripherals' lines; VBLANK, DMA, timers and lightpen are tied low. Both trace benches put `ps1_irq` in front of the CPU and drive its sources from the `0x1F802104` port; the reference interpreter models the controller; the shared handler and the random programs acknowledge `I_STAT`. New `irq_controller` program; a level-triggered, lane-blind or unmasked variant of `ps1_irq` fails it. `make cpu_trace` 33/33, `make system_trace` 23/23; 620 random programs on `ps1_cpu` and 100 on the `ps1` top match. Vivado synthesizes `ps1_irq` (45 flip-flops). | Gate 3 |
| 1.7 | 2026-11-14 | `bfe3bba2` | **Gate 3: COP0, exceptions and interrupts checked against the reference model.** `sw/tools/ps1_mips_ref.py` models COP0 (SR, Cause, EPC, BadVAddr, PRId 2, MFC0 delayed, MTC0 masks, RFE) and every exception the PS1 takes without a GTE (Int, AdEL, AdES, Syscall, Break, RI, CpU, Ov), and the traces gain an `X` stream (code, BD, EPC, BadVAddr); the monitor no longer logs an instruction an exception kills in execute. Interrupts are replayed: the RTL runs first and the model takes each interrupt at the same instruction, checking it was pending and enabled. New directed programs `cop0`, `exceptions` and `interrupts` with a shared handler (`sw/cpu/ps1_cpu_exc.inc`); the benches drive `i_irq` from a port at `0x1F802104`. Random programs now raise interrupts too (9,196 across 600 programs, all matched), and the generator keeps values an interrupt could change out of branch decisions. aoR3000: `PRID` option, MFC0 in `LOAD_DELAY_SLOT`, and four R3000 fixes (BadVAddr on address errors, Cause write mask, IP0/IP1 kept on exception entry, Cause.BD and EPC after branches not taken). `make cpu_trace` 32/32, `make system_trace` 22/22. | Gate 3 (all but the interrupt controller) |
| 1.6 | 2026-11-14 | `bfe3bba2` | **Gate 2 system trace; open-bus responder; RAM mirrors (BUG-047 opened).** New `make system_trace`, part of `make sim`: `hvl/ps1_trace_tb.sv` runs the Gate 1 programs on the `ps1` top level, with each program loaded into `ps1_bios` through `BIOS_FILE` and main RAM preloaded into `ps1_ram`, and checks the trace against the reference interpreter; all 19 programs match, and a `ps1_ram` byte-lane bug fails `memory` and every random program. The trace logic moves to `hvl/ps1_cpu_trace_monitor.sv`, shared with `ps1_cpu_trace_tb`. `ps1.sv`: main RAM decodes up to `0x007FFFFF` (2 MB mirrored four times, as on the PS1), and an open-bus responder acknowledges any access no slave decodes, and writes to the BIOS, a cycle later (reads `0xFFFFFFFF`); before, any such access stalled the CPU for good. `memory_map.S` gains a RAM-mirror store and a kuseg read of the BIOS. `run_cpu_trace.py` gains `--bios-file` and `--label`. `BUG-047`: the GPU, SPU, I/O and CD-ROM stubs drive no outputs. | Gate 2: byte lanes through `ps1_ram` |
| 1.5 | 2026-11-14 | `bfe3bba2` | **The PS1's CPU, not an R3000 (BUG-044 and BUG-045 closed, BUG-046 opened).** aoR3000 gains four parameters, upstream behavior by default ([aoR3000 README](../../cpu/aor3000/README.md#ps1-options)); `ps1_cpu` sets `TLB_ENABLE=0` (kuseg, kseg0 and kseg1 map to `vaddr & 0x1FFFFFFF`, kseg2 untranslated), `DATA_CACHE_ENABLE=0`, `LOAD_DELAY_SLOT=1` (the instruction after a load reads the old value; LWL/LWR take the pending load; a second load cancels the first, as in DuckStation) and `MULDIV_REPLACE=1` (a later MULT, DIV, MTHI or MTLO wins over a running operation). `ps1_cpu` serves the 1 KB scratchpad (physical `0x1F800000`) from block RAM and stores the cache-control register (`0xFFFE0130`), neither on the external bus. The four `cpu_probe` programs become the graded `load_delay`, `hilo_overlap` and `memory_map` programs and `cpu_probe` is removed; the random generator now exercises load-delay reads (40-80 per program), overlapping HI/LO writes, a kuseg or kseg1 alias, the scratchpad and the cache-control register. `make cpu_trace`: 29 of 29 programs match, plus 620 random and 20 long programs in a wider run; turning any one option back off fails its directed program and 5-10 of 10 random programs. `hvl/ps1_cpu_tb.sv` now honors byte enables (the data cache had hidden that it wrote whole words) and stores each loaded value two instructions after its load. Vivado synthesizes `ps1_cpu` alone for the `xc7a35t` with no errors or critical warnings; the scratchpad takes four RAMB18. | `BUG-044`, `BUG-045`; Gate 1 complete |
| 1.4 | 2026-11-14 | `bfe3bba2` | **Gate 1 trace suite (FEAT-040; BUG-044 and BUG-045 opened).** New `make cpu_trace`, now part of `make sim`: `hvl/ps1_cpu_trace_tb.sv` runs a program on `ps1_cpu` with random bus wait states and writes the instructions leaving aoR3000's execute stage, its register-file writes and its bus stores; `sw/tools/ps1_mips_ref.py`, a new R3000A reference interpreter following DuckStation's rules, writes the same trace, and the two must match. Six self-checking directed programs (`sw/cpu/`: ALU, shifts, multiply/divide with the R3000A edge cases, every branch and jump form, every load/store form at every alignment through the cached and uncached windows, pipeline hazards) and 20 constrained-random programs from `sw/tools/ps1_cpu_random.py` all match, as do 620 more random programs in a wider run. New `make cpu_probe` runs four probes of PS1 CPU behavior; all four show aoR3000 differing: it interlocks loads instead of exposing the load delay slot, lets a running DIV overwrite a later MULT's HI/LO (`BUG-044`), caches kseg0 data, and maps kuseg through a TLB (`BUG-045`). Gate 1 is complete apart from the load delay slot. | Gate 1 (all but `BUG-044`) |
| 1.3 | 2026-11-01 | _pending_ | **ASIC preparation (VER-018).** `make librelane_prepare` now elaborates `ps1`: the Makefile sets `LIBRELANE_TOP := $(FPGA_SYNTH_TOP)`, adds `PS1_HDL_FILES` to the LibreLane source list (they stay out of `VERILOG_HDL_FILES`, which the smoke benches compile) and passes `--allow-use-before-declare` for the embedded aoR3000. Before, the target named the `ps1` top without its source and the repository aggregate counted the unit as passing with no top prepared. | `VER-018` (part) |
| 1.2 | 2026-10-25 | _pending_ | **File list in `inc/`.** The unit's file lists move from the Makefile to `inc/ps1_filelist.mk`, which includes the `aoR3000` core's list (its RTL now under `cpu/aor3000/hdl/`), so the unit meets the repository unit contract. `make sim` and `make top_lint` give the same results. | BUG-013 (part) |
| 1.1 | 2026-10-13 | `e235f1f6`, `37f72ad5`, `cdc4571e` | **FPGA synthesis; block-RAM main memory.** The Makefile gains the shared `xilinx_synth` / `altera_synth` targets with top `ps1`, built from the `aoR3000` sources and `hdl/*.sv`. `BIOS_FILE` is an untyped parameter in `ps1` and `ps1_bios`, because Quartus cannot pass a string-typed parameter to `$readmemh`. `ps1_ram` stores one byte-wide memory per lane and resets neither the memory nor its read register, so both tools map it to block RAM; `o_rdat` is no longer cleared by reset. Both tools complete synthesis: Vivado on the `xcku035`, which the Makefile selects because the main RAM needs 512 RAMB36 (520 of 540 block RAM tiles used), reporting the still-empty `ps1_gpu`, `ps1_spu`, `ps1_io` and `ps1_cdrom` as black boxes; Quartus with an empty netlist, since nothing reaches a top-level output yet. `make sim` passes. | _none_ |
| 1.0 | 2026-08-06 | `aoR3000` vendored | **Structural integration complete.** All PS1 sub-modules (`ps1_cpu`, `ps1_cpu_coprocessor_2`, `ps1_gpu`, `ps1_spu`, `ps1_ram`, `ps1_bios`, `ps1_io`, `ps1_cdrom`) wired together on shared system bus in `ps1.sv`. `ps1_cpu` wraps BSD-licensed aoR3000 R3000A core. Memory slaves (RAM/BIOS) provide read/write paths with parameterizable BIOS image load via `BIOS_FILE`. CPU smoke verifies BIOS fetch from reset vector, integer arithmetic/logic, shifts, multiply, R0 immutability, branches (taken/not-taken), JR/JALR delay slots, and signed/unsigned sub-word accesses. | Gate 0, Gate 1 (partial) |

---

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — CC BY 4.0
