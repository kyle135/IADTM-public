# mips32_1x4 — Quad-Core MIPS32 CPU Complex

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Version:** 1.0 (Initial RTL)  
**Date:** 2026-07-03  
**Status:** RTL, wrapper integration simulation, and EP4CGX150 implementation complete; on the board, stage-0 boots and `dctest` passes on all four cores; Linux bring-up pending

---

## Overview

`mips32_1x4` is a quad-core (4×) MIPS32 Release 1 CPU complex designed for FPGA SoCs. It aggregates four independent `mips32_1` 5-stage in-order scalar pipelines behind:

- **Per-core `icache_4kb`** — a direct-mapped 4 KB block-RAM instruction cache (the 4-way logic cache it replaces was removed in `7ccc556b` after overflowing the EP4CGX150)
- **Per-core `dcache_4kb`** — a direct-mapped 4 KB write-through data cache (`DCACHE_ENABLE`, default 1), kept coherent by snooping every store on the shared data bus
- **Per-core CP1** (`FPU_ENABLE`, default `4'b1111`); no shared FPU
- **Shared AHB instruction and data arbiters** (held round-robin grants)
- **Unified clock domain** with flexible reset
- **Per-core interrupt routing and inter-processor interrupts** ([`mips32_1x4_irq_ctrl`](#interrupt-control-registers))
- **JTAG debug** ([`mips32_1x4_debug`](#jtag-debug), `DEBUG_ENABLE`): memory and register access, per-core hold and fetch-address samples over the USB-Blaster

This unit is intended for multi-core FPGA research, embedded Linux SoCs, and heterogeneous compute systems.

---

## Architecture

### Top-Level Hierarchy

```
mips32_1x4 (top)
├── mips32_1[0]  (core 0)
├── dcache_4kb[0], icache_4kb[0]
├── mips32_1[1]  (core 1)
├── dcache_4kb[1], icache_4kb[1]
├── mips32_1[2]  (core 2)
├── dcache_4kb[2], icache_4kb[2]
├── mips32_1[3]  (core 3)
├── dcache_4kb[3], icache_4kb[3]
├── ahb_4_to_1_arbiter (instruction bus)
├── ahb_n_to_1_arbiter (data bus: the cores, then the debug master)
├── mips32_1x4_debug (DEBUG_ENABLE = 1: data-bus master NUM_CORES, behind the dbg_* JTAG node)
└── mips32_1x4_irq_ctrl (between the data arbiter and the d_* port)
```

### Key Features

| Feature | Value |
|---------|-------|
| **Cores** | 4× mips32_1 (MIPS32 Release 1) |
| **Pipeline** | 5-stage (IF/ID/RD/EX/WB) per core; branches resolve in RD, loads and stores run in EX |
| **I-Cache** | 4KB per core, direct-mapped (256 lines × 16 bytes), block RAM |
| **D-Cache** | 4KB per core, direct-mapped, write-through, no write allocate, snooped (`DCACHE_ENABLE`, default 1) |
| **FPU** | Per-core CP1, single precision (`FPU_ENABLE`, default `4'b1111`) |
| **Bus Arbitration** | Round-robin; grant held through AHB wait states |
| **Instruction Bus** | Unified 32-bit AHB master port |
| **Data Bus** | Unified 32-bit AHB master port |
| **Interrupts** | 6 external lines routed per core; IPIs on HW4 (IP6) |
| **Clock** | Single unified domain |
| **Reset** | Active-low asynchronous reset (async to clock) |
| **Debug** | Optional JTAG debug block (`DEBUG_ENABLE`): bus access, per-core hold, fetch samples |

### Memory Map (Physical)

Only the last window is inside the complex. The others belong to the system; the rows below
are the EP4CGX150 board's (`qmtech_ep4cgx150/hdl/fpga_top.sv`). The caches treat
`0x0000_0000`–`0x0FFF_FFFF` as cacheable (`CACHEABLE_BASE`/`CACHEABLE_MASK`, and HPROT[3]).

| Address Range | Size | Purpose | Notes |
|---|---|---|---|
| 0x0000_0000 — 0x0FFF_FFFF | 256 MB window | SDRAM (cacheable) | System; shared by all cores |
| 0x1000_0000 — 0x1000_01FF | 8 × 64 B | APB peripherals (VGA, UART, SPI NOR, SDRAM #2, SD card) | System (GX150); `d_*` only |
| 0x1FC0_0000 — 0x1FC0_3FFF | 16 KB | Boot ROM | System (GX150); on both `i_*` and `d_*` |
| 0x1FFE_0000 — 0x1FFE_00FF | 256 B | Interrupt control, IPI and run-control registers | Served inside the complex; never reaches `d_*` |

### Interrupt Control Registers

`mips32_1x4_irq_ctrl` has one 16-byte bank per core at `0x1FFE_0000 + (core * 0x10)`, in kseg1 at
`0xBFFE_0000 + (core * 0x10)`. A core finds its number in `EBase.CPUNum`. Any core can access
any bank, so core 0 can route interrupts for the others. Accesses complete with no wait states
of their own, though one that overlaps a stalled external transfer waits for it.
[`mips32_1x2`](../mips32_1x2/README.md) uses the same block with `IRQ_CTRL` = 1, so a change
here should also pass its `make verilator_sysbus` and `make verilator_irq`.

| Offset | Name | Access | Reset | Bits |
| --- | --- | --- | --- | --- |
| `+0x0` | `IRQ_MASK` | RW | `0x3F` | `[5:0]`: external lines routed to this core |
| `+0x4` | `IRQ_STATUS` | RO | - | `[5:0]`: external lines after `IRQ_MASK` |
| `+0x8` | `IPI_PENDING` | RW1C | `0x00` | `[7:0]`: messages pending; write 1 to clear |
| `+0xC` | `IPI_SET` | W1S | - | `[7:0]`: write 1 to set this core's `IPI_PENDING` bit; reads as 0 |

- **Delivery:** a nonzero `IPI_PENDING` drives the core's HW4, which is `Cause.IP6`. It ORs with
  external line 4 after `IRQ_MASK`; `IRQ_MASK` does not gate it, so mask IPIs with `Status.IM6`.
  HW5 shares IP7 with the CP0 timer, and the GX150 board drives HW0 from its peripherals.
- **Reset:** every line reaches every core, so software that ignores this block sees the old
  broadcast behaviour.
- **Messages:** the 8 bits mean whatever software decides; nothing records the sender. Set and
  clear need no read-modify-write and no lock, and bits set by different cores accumulate.
- **Access:** only byte 0 of each word holds register bits, so a store that does not cover byte 0
  changes nothing. Offsets `0x40-0x7F`, `0xA0-0xBF` and `0xC4-0xFF` read as 0 and ignore
  writes. Register stores do not clear another core's LL reservation.

### Run Control Registers

In the same window, for core 0 to start the others (added 2026-11-19):

| Offset | Name | Access | Reset | Bits |
| --- | --- | --- | --- | --- |
| `0x80 + 4n` | `START_PC[n]` | RW | `0` | `[31:2]`: where core n starts once released; `[1:0]` read 0. Written only by a word store; `START_PC` of a core beyond `NUM_CORES` reads 0 |
| `0xC0` | `CORE_RUN` | RW | `CORE_RUN_RESET` | `[NUM_CORES-1:0]`: bit n = 0 holds core n in reset. Bit 0 reads 1 and cannot be cleared |

- **Parameter:** `CORE_RUN_RESET` (default `4'b1111`) is `CORE_RUN` after reset. With the default
  every core runs from reset, as before. The GX150 build sets `4'b0001`, so cores 1-3 stay in
  reset and make no bus requests until core 0 releases them. `NUM_CORES` is at most 8.
- **Parameter:** `FPU_ENABLE` (default `4'b1111`): bit n = 1 gives core n its own CP1 (FPRs,
  FCSR and FP datapath); 0 builds it without one (Config1.FP = 0, CP1 encodings raise
  Coprocessor Unusable, CE = 1). CP1 is per core, never shared, so there is no FPU arbitration;
  software saves FP state per thread (see the `coprocessor_1` README §6.1).
- **Parameters:** `SHADOW_SETS` (1), `BIG_ENDIAN` (0), `EJTAG` (0), `MIPS16` (0),
  `SMALL_PAGES` (0), `MULTIPLY_PIPE` (0; 1 in `asic_top`), `ADDRESS_PIPE` (0; 1 in `asic_top`), `FAST_ADD` (0; 1 in `asic_top`), `TLB_WRITE_PIPE` (0; 1 in `asic_top`), `FP_COMPARE_PIPE` (0; 1 in `asic_top`; the core's `FP_CMP_STAGE`) and `TLB_ENTRIES` (16) pass to every core (FEAT-051; the [`mips32_1` README](../mips32_1/README.md) describes each).
  `DATA_IDLE_READY` (0; 1 in `asic_top`) goes to `mips32_1x4_irq_ctrl` as `IDLE_READY`: it says that `d_HREADY` is high
  whenever no transfer is in its data phase, so that the cores' `HREADY` needs no address decode.
  `EIC_ENABLE` is not offered: `mips32_1x4_irq_ctrl` routes `hw_irq`. Ports `nmi`,
  `soft_reset` and `dint` carry one bit per core; a rising edge requests an NMI, a soft
  reset or (with `EJTAG`) a debug interrupt on that core only. Tie them to 0 if unused, as
  the GX150 build does.
- **EJTAG TAP chain** (FEAT-086, with `EJTAG`): ports `ej_tck`, `ej_tms`, `ej_tdi`,
  `ej_trst_n` in and `ej_tdo`, `ej_tdo_oe`, `ej_prrst`, `ej_perrst` out. The cores' TAPs form
  one chain, TDI → core 0 → ... → core `NUM_CORES`-1 → TDO, with TCK, TMS and TRST* shared and
  one 5-bit IR per core; `ej_tdo_oe`, `ej_prrst` and `ej_perrst` are the OR of the cores'.
  This is separate from the `dbg_*` debug node. The GX150 build ties `ej_trst_n` low.
- **Release:** core 0 writes `START_PC[n]`, then sets bit n of `CORE_RUN`. Core n leaves reset at
  the boot ROM, where the GX150 `crt0.S` reads `START_PC[CPUNum]` and jumps there, or spins at
  `park` if it is 0. Clearing the bit again puts the core back in reset.

```
    lui   t0, 0xBFFE        # run-control window, kseg1
    la    t1, entry1
    sw    t1, 0x84(t0)      # START_PC[1]
    ori   t1, zero, 0x3
    sw    t1, 0xC0(t0)      # CORE_RUN: release core 1
```

```asm
# Send message bit 0 to core 2, then clear it in core 2's handler.
    lui   t0, 0xBFFE
    ori   t1, zero, 1
    sw    t1, 0x2C(t0)      # IPI_SET, core 2
...
    lw    k0, 0x28(t0)      # IPI_PENDING, core 2
    sw    k0, 0x28(t0)      # clear the bits just read
```

### JTAG Debug

`HW-017`, added 2026-12-01. With `DEBUG_ENABLE = 1`, `mips32_1x4_debug` is a fifth master on
the data bus (after the four cores) and reads its commands from a JTAG data register. It
does not stop or single-step a core and cannot read core registers; it gives:

- **Bus access:** single byte, halfword or word reads and writes of any physical address
  on the data bus: SDRAM, peripherals, the boot ROM and this complex's interrupt and
  run-control window (`0x1FFE_0000`). Its stores are snooped by every I- and D-cache and
  clear LL reservations, like another core's; its reads see memory, which the
  write-through D-caches keep current. So a program loaded into SDRAM while cores run
  cached code is fetched fresh.
- **Hold:** a per-core debug hold, ANDed into each core's reset with `CORE_RUN`. Unlike
  `CORE_RUN` it can stop core 0. A released core restarts at the boot ROM; the GX150
  `crt0.S` then jumps to a nonzero `START_PC[n]`, for core 0 too. To run a loaded
  program on core n: hold it, write `START_PC[n]`, set its `CORE_RUN` bit (n > 0),
  release it. Like clearing `CORE_RUN`, holding a core mid-transfer abandons the transfer.
- **Fetch samples:** each core's last instruction-fetch address (physical; exact for
  uncached fetches, the I-cache line for cached ones), to see where a core is running or
  stuck.

**Ports:** `dbg_tck`, `dbg_tdi`, `dbg_tdo`, `dbg_cdr`, `dbg_sdr`, `dbg_udr` are a virtual
JTAG node's signals (Altera `sld_virtual_jtag`: `tck`, `tdi`, `tdo`,
`virtual_state_cdr/sdr/udr`), so the block itself is vendor-neutral and the board
instantiates the node (GX150: node 0). With `DEBUG_ENABLE = 0` (the default) nothing is
built, the inputs are unused and `dbg_tdo` is 0.

**Scan protocol:** one data register of `80 + 32 * NUM_CORES` bits (208). Capture-DR loads
the status; the bits shifted in are the next command, which runs once Update-DR ends the
scan. The full layout is in the [`mips32_1x4_debug.sv`](hdl/mips32_1x4_debug.sv) header:

| Command bits | Field | | Status bits | Field |
| --- | --- | --- | --- | --- |
| `[3:0]` | 0 NOP, 1 READ, 2 WRITE, 3 HOLD | | `[7:0]`, `[11:8]`, `[15:12]` | ID `0x4D`, version 1, `NUM_CORES` |
| `[7:4]` | key `0xD` (else a NOP) | | `[16]`, `[17]`, `[23:20]` | BUSY, DROPPED, SEQ (completed commands mod 16) |
| `[9:8]` | size: byte, half, word | | `[31:24]`, `[39:32]` | hold mask, cores out of reset |
| `[47:16]` | address, or the hold mask | | `[79:48]` | RDATA: the bus word of the last READ |
| `[79:48]` | write data | | `[80+32n +: 32]` | FETCH[n] |

A command that arrives while a transfer is pending is dropped and flagged. The command
crosses to the CPU clock through a toggle synchronizer; the status is read unsynchronized,
because its fields change only when a command arrives or a transfer ends, and RDATA is
written a cycle before BUSY clears. The board SDC makes `altera_reserved_tck` asynchronous
to every other clock.

**Host tool:** [`host/mips32_1x4_dbg.py`](host/mips32_1x4_dbg.py), with Quartus 18.0
`quartus_stp` and the USB-Blaster (on the Windows host, attach the blaster to WSL first).
It keeps one `quartus_stp` session open ([`host/mips32_1x4_dbg.tcl`](host/mips32_1x4_dbg.tcl))
and pipelines commands, each scan's capture confirming the previous command:

```bash
cd iadtm_ip/units/cpu/mips32_1x4/host
./mips32_1x4_dbg.py status                     # hold/run state and each core's fetch address
./mips32_1x4_dbg.py read 0xBFFE00C0            # CORE_RUN (kseg addresses map to physical)
./mips32_1x4_dbg.py hold 0x1                   # stop core 0
./mips32_1x4_dbg.py load prog.bin 0x00100000   # write, then read back and verify
./mips32_1x4_dbg.py run 0 0x80100000           # core 0 restarts there through crt0
./mips32_1x4_dbg.py write --size b 0x00100003 0x5A   # one byte (reads return the whole word)
./mips32_1x4_dbg.py selftest                   # encoding and batching, no hardware
```

### Boot Sequence

1. **Reset** → core 0 starts at 0xBFC0_0000 (kseg1; the boot ROM at physical 0x1FC0_0000). With `CORE_RUN_RESET = 4'b0001` (GX150),
   cores 1-3 stay in reset and make no bus requests; with the default `4'b1111` they start too.
2. **CPU0 runs the bootloader**, then writes `START_PC[n]` and sets `CORE_RUN` bit n for each core
   it starts (see Run Control Registers).
3. **A released core starts at the boot ROM**, reads its `START_PC` and jumps there (GX150
   `crt0.S`; a zero `START_PC` parks it).

---

## Files & Components

### HDL (`hdl/`)

| File | Purpose | Lines |
|------|---------|-------|
| **mips32_1x4.sv** | Top-level quad-core wrapper with generate loops for core instantiation | ~570 |
| **ahb_4_to_1_arbiter.sv** | Held round-robin 4-to-1 AHB arbiter (instruction bus) | ~240 |
| **ahb_n_to_1_arbiter.sv** | The same arbiter for 2-8 masters (packed-array ports); the data bus, with the debug master as master `NUM_CORES` | ~170 |
| **mips32_1x4_debug.sv** | JTAG debug (`HW-017`): virtual JTAG data register, single-transfer AHB master, per-core hold, fetch-address samples | ~290 |
| **mips32_1x4_irq_ctrl.sv** | Per-core interrupt routing, IPI and run-control registers; taps the data bus after the arbiter | ~240 |
| **icache_4kb.sv** | Per-core direct-mapped I-cache: tags in M9K, data in four 256 x 32 M9K banks (one per word of a line), valid bits in flip-flops; with `CACHE_SRAM_MACRO` defined (IADTM_1000 only) tags and data are SRAM macros instead; AHB slave for refills plus a line port that returns a whole line the cycle after a lookup (FEAT-039); snoops every store on the shared data bus. `HIT_PIPE = 1` (the wrapper's `ICACHE_HIT_PIPE`, set by `asic_top`) registers a burst's tag compare, one more wait on its first beat, so the tags no longer reach the bus arbiter in one clock; line port hits are unchanged | ~390 |
| **dcache_4kb.sv** | Per-core direct-mapped write-through D-cache: tags and data in M9K, valid bits in flip-flops; with `CACHE_SRAM_MACRO` defined (IADTM_1000 only) tags and data are SRAM macros instead; no write allocate, 4-beat line fills, byte-lane store merge; stores and uncached requests pass straight to the arbiter; snoops other cores' stores; `ENABLE = 0` builds it as wires. `HIT_PIPE = 1` (the wrapper's `DCACHE_HIT_PIPE`, set by `asic_top`) registers the tag compare and the word read: a load hit takes one wait state and a miss starts one clock later, so the RAMs no longer reach the core in one clock; stores cost nothing more | ~360 |
| **boot_rom_ahb.sv** | AHB-Lite boot ROM (`DEPTH_WORDS` x 32, `$readmemh` image); synchronous read, so it maps to M9K. Not instantiated by `mips32_1x4`; the board instantiates it | ~90 |
| **boot_rom.hex** | Stage-0 image, written by the GX150 board's `make bootrom_sync` (generated; not tracked) | — |

### Host tools (`host/`)

| File | Purpose |
|------|---------|
| **mips32_1x4_dbg.py** | JTAG debug CLI: `status`, `read`, `write`, `dump`, `load`, `hold`, `run`, `selftest` |
| **mips32_1x4_dbg.tcl** | `quartus_stp` scan server the CLI keeps open (`S <hex>` in, `R <hex>` out) |

### Build (`inc/`)

| File | Purpose |
|------|---------|
| **mips32_1x4_filelist.mk** | Verilog file list and dependencies (includes mips32_1 core filelist) |

### Testbench (`hvl/`)

| File | Status |
|------|--------|
| **mips32_1x4_tb.sv** | Directed four-client fairness, reset, and AHB wait-state regression |
| **mips32_1x4_irq_ctrl_tb.sv** | `mips32_1x4_irq_ctrl` against a reference model: every register, routing, sub-word stores, stalled address and data phases, and 60,000 random bus operations, with `IDLE_READY` 0 and 1. `make irq_ctrl_check` |
| **mips32_1x4_fpu_tb.sv** | Per-core FPU with `FPU_ENABLE = 4'b0111` (`make fpu_check`, with and without random stalls): all four cores run at once, each sets FCSR.RM to its CPUNum and divides 1.0 by 3.0, so cores 0-2 log 1/3 rounded in their own mode, 2·(CPUNum + 1) from their own FPRs and their own FCSR; core 3 logs Config1.FP = 0 and takes Coprocessor Unusable (CE = 1) on its CTC1 |
| **mips32_1x4_opts_tb.sv** | FEAT-051 options and per-core inputs (`make opts_check`: `OPTS` 0 and 1, each with and without random stalls). With `OPTS = 1` every core is built with `SHADOW_SETS = 4`, `BIG_ENDIAN`, `EJTAG`, `MIPS16`, `SMALL_PAGES` and `TLB_ENTRIES = 32`, and logs Config.BE, Config1.MMUSize/CA/EP, Config3.SP and SRSCtl.HSS to match. Then `nmi[2]`, `soft_reset[1]` and `dint[3]` rise together: core 2 alone takes the NMI, core 1 alone the soft reset and core 3 alone the debug interrupt, each with ErrorEPC or DEPC at its spin loop. With `OPTS = 0` the fields read 0 and core 3 ignores `dint`. Seven wrapper mutants (a swapped or tied input, each option not passed) all fail it |
| **mips32_1x4_run_tb.sv** | Run control with four real cores and `CORE_RUN_RESET = 4'b0001` (`make run_check`, with and without random stalls): held cores make no fetch, clearing `CORE_RUN` does not stop core 0, released cores start at their `START_PC`, a zero `START_PC` parks, a byte store leaves `START_PC` unchanged; a mutant without the reset gating fails it |
| **mips32_1x4_irq_tb.sv** | Four real cores, with and without random bus stalls: IPI ring, an external line re-routed by each handler, simultaneous IPIs to one core, and main-loop counts that must rise by exactly one across every interrupt. `make irq_check` |
| **ahb_4_to_1_arbiter_tb.sv** | Arbiter address and data phases, including write data that follows the data-phase owner. `make verilator_arbiter_phase_smoke` |
| **ahb_n_to_1_arbiter_tb.sv** | `ahb_n_to_1_arbiter` at four masters against `ahb_4_to_1_arbiter`, every output every cycle under random inputs and resets; then five legal masters with slave wait states: each served, data phases and read data attributed to the right master. `make arbiter_n_check` |
| **mips32_1x4_debug_tb.sv** | JTAG debug through scans, as the hub drives them, with four real cores: identity, reads under contention, ROM and window reads, byte/halfword/word lanes, hold of core 0, program load and readback, `START_PC`/`CORE_RUN` through the bus, fetch samples, D- and I-cache coherence with the debugger's stores, dropped commands, the key. `make debug_check` runs it with and without stalls and at a fast TCK; mutants whose D- or I-caches ignore debug stores must fail |
| **boot_rom_ahb_tb.sv** | `boot_rom_ahb` against a reference model that reads the image itself: sequential fetches, holds through IDLE/BUSY/deselect/reset, top word and wrap, ignored writes, 20,000 random cycles. `make boot_rom_check` runs it at 4 K and 16 K words on the fixture and, when it exists, on `hdl/boot_rom.hex` |
| **icache_smc_tb.sv** | Self-modifying code through a real core and `icache_4kb`: SYNCI and CACHE must make a rewritten line run; HPROT[3] on every fetch and store (kseg1, kseg0, TLB N=1 and N=0); mutants must fail (`make icache_smc_check`) |
| **dcache_4kb_tb.sv** | `dcache_4kb` against a reference model: every load must return memory's value; hit/miss, downstream beats and hit timing predicted; sweeps, poisoned fills, unaligned and uncached stores; random traffic with wait states and refused address phases; three mutants must fail (`make dcache_check`) |
| **dcache_core_tb.sv** | Real cores with the D-cache on and off, 0 and 2 wait states, running one program (sub-word, LWL/LWR/SWL/SWR, kseg1 alias, LL/SC, CACHE, eviction): all four must agree; a mutant must fail (`make dcache_core_check`) |
| **mips32_1x4_coh_tb.sv** | Four real cores with D-caches on and off: message passing through cached data and a cached flag, a 64-increment LL/SC counter, and code rewritten by another core; mutants without D- or I-cache snoops must fail (`make coh_check`) |
| **mips32_1x4_perf_tb.sv** | FEAT-015 step 6 workload W1: four cores loop over private arrays from kseg0 with D-caches on or off and a fixed bus latency (`+LAT=n`); results checked (`make perf_report`) |
| **mips32_1x4_perf_probe.svh** | Simulation-only cache and bus counters (hierarchical probes) included by the coherency and performance benches |
| **fetch_cpi_tb.sv** | FEAT-039: one core through `icache_4kb` runs six fetch kernels (cached and uncached) from kseg0/kseg1 and reports cycles per instruction, line-buffer reloads and I-cache hits/misses each, with and without the line port; `+LAT=n`, `+TRACE`; a one-line loop must need no reload and the uncached kernel must stay under 2.9 CPI at latency 0; mutants without the branch defer or early restart must fail (`make fetch_cpi`) |
| **boot_rom_ahb_tb.hex** | Test image: 600 distinct nonzero words, so a wrong address cannot read back a matching word |

Synthesis and P&R use the shared LibreLane targets from `iadtm_ip/inc/tools.mk`; FPGA implementation uses the EP4CGX150 board project's Quartus flow.

---

## Integration & Usage

### As an IP Unit

Include the filelist in your SoC top-level:

```makefile
include $(IADTM_IP_DIRECTORY)/units/cpu/mips32_1x4/inc/mips32_1x4_filelist.mk
```

### Module Instantiation

```systemverilog
mips32_1x4 #(
    .ADDR_BITS(32),
    .DATA_BITS(32),
    .NUM_CORES(4)
) u_cpu_complex (
    .clk        (cpu_clk),
    .rst_n       (cpu_rst_n),
    
    // Instruction bus (to SDRAM or L2 cache)
    .i_HSEL     (i_HSEL),
    .i_HADDR    (i_HADDR),
    .i_HWRITE   (i_HWRITE),
    .i_HSIZE    (i_HSIZE),
    .i_HTRANS   (i_HTRANS),
    .i_HPROT    (i_HPROT),
    .i_HWDATA   (i_HWDATA),
    .i_HRDATA   (i_HRDATA),
    .i_HREADY   (i_HREADY),
    
    // Data bus (to SDRAM or L2 cache)
    .d_HSEL     (d_HSEL),
    .d_HADDR    (d_HADDR),
    .d_HWRITE   (d_HWRITE),
    .d_HSIZE    (d_HSIZE),
    .d_HTRANS   (d_HTRANS),
    .d_HPROT    (d_HPROT),
    .d_HWDATA   (d_HWDATA),
    .d_HRDATA   (d_HRDATA),
    .d_HREADY   (d_HREADY),
    
    // External interrupt lines (routed per core by IRQ_MASK)
    .hw_irq     (hw_irq[5:0]),

    // Per-core NMI, soft reset and EJTAG debug interrupt (FEAT-051; tie to 0 if unused)
    .nmi        (4'b0),
    .soft_reset (4'b0),
    .dint       (4'b0),

    // JTAG debug node (DEBUG_ENABLE = 1; tie the inputs to 0 otherwise)
    .dbg_tck    (vjtag_tck),
    .dbg_tdi    (vjtag_tdi),
    .dbg_tdo    (vjtag_tdo),
    .dbg_cdr    (vjtag_cdr),
    .dbg_sdr    (vjtag_sdr),
    .dbg_udr    (vjtag_udr)
);
```

### FPGA Integration (EP4CGX150)

`qmtech_ep4cgx150/hdl/fpga_top.sv` instantiates `mips32_1x4` as `u_cpu` with
`CORE_RUN_RESET = 4'b0001` and `DEBUG_ENABLE = 1`. Its `i_*` and `d_*` ports go to the board's
boot ROM (both ports), the APB peripheral window (`d_*`) and the SDRAM sequencer, and core 0
releases cores 1-3 through run control.

---

## Performance Characteristics

### Measured EP4CGX150 Resource Utilization

Quartus Prime 18.0 fits of the full EP4CGX150 board design (`EP4CGX150DF27I7`). The 2026-11-08
fits are of the RTL of that date (FEAT-015 steps 1-5, FEAT-039 steps 1-4), with the D-caches off
(then the default) and on (`DCACHE_ENABLE = 1` on `u_cpu`, the default since 2026-11-21), run as
separate revisions. Later fits: 111,040 LEs with the D-caches on (2026-11-21 board test),
104,300 LEs with JTAG debug (2026-12-01) and 113,797 LEs (2026-11-24, `mips32_1` rev 7.21):

| Resource | 2026-11-08, D-caches off | 2026-11-08, D-caches on | 2026-11-07 |
| --- | --- | --- | --- |
| **Logic Elements** | 105,987 (71%) | 110,817 (74%) | 100,849 (67%) |
| **Registers** | 31,743 (21%) | 33,143 (22%) | 30,584 (20%) |
| **M9K blocks** | 52 / 720 (7%) | 72 / 720 (10%) | - |
| **Block Memory Bits** | 413,696 (6%) | 565,248 (9%) | 414,720 (6%) |
| **9-bit Multiplier Elements** | 80 (11%) | 80 (11%) | 80 (11%) |
| **25 MHz CPU clock: worst setup slack** | +6.605 ns (Fmax 29.94 MHz) | +6.685 ns (Fmax 30.02 MHz) | +4.709 ns |
| **Worst hold slack** | +0.118 ns | +0.078 ns | +0.087 ns |

The four D-caches cost 4,830 LEs and 20 M9K (5 each: 4 data, 1 tag) and no timing: the worst
CPU-clock path in both 2026-11-08 fits runs from CP0 EntryHi through the MMU to the ALU result,
not through a cache. Each fit peaked at about 3.4 GB of memory and took about 22 minutes
(synthesis, fit and timing).

The 2026-11-07 fit, before the caches' valid bits moved to flip-flops and the I-cache line
port was added:

| Resource | Current Design | EP4CGX150 Utilization |
| --- | --- | --- |
| **Logic Elements** | 100,849 | 67% |
| **Registers** | 30,584 | 20% |
| **Block Memory Bits** | 414,720 | 6% |
| **9-bit Multiplier Elements** | 80 | 11% |

Its worst setup slack on the 25 MHz CPU clock was +4.709 ns and worst hold slack +0.087 ns
across the timing models. `mips32_1x4_irq_ctrl` takes 84 LEs and 65 registers.

The boot ROM has been block RAM since `FEAT-014` (2026-10-30): `boot_rom_ahb` reads its
array at the address-phase clock edge into a register with no reset, which Quartus infers as
an M9K ROM. The board has two copies at 16 M9K blocks each (131,072 bits). Each `icache_4kb`
takes 5 M9K blocks: 4 for data (32,768 bits, one 256 x 32 bank per word of a line) and 1 for
tags (5,120 bits); each `dcache_4kb` takes the same 5 when enabled.

---

## Known Limitations & Future Work

### Current Limitations

1. **D-caches on by default** — `DCACHE_ENABLE = 1` since 2026-11-21, after the EP4CGX150 board test: `qmtech_ep4cgx150/sw/src/dctest.c` passed on all four cores, three runs out of three (cached and uncached reads and stores, byte and halfword lanes, same-index conflicts, message passing between cores through cached memory, and LL/SC and lock-protected counters). `DCACHE_ENABLE = 0` builds each `dcache_4kb` as wires. With them on, every store accepted on the shared data bus clears that index in the other cores' D-caches and in every I-cache, so data and code stay coherent across cores (`make coh_check`). DMA from outside the complex is not snooped
   - *Note:* a snoop clears the index without reading the tag, so it can drop an unrelated line on the same index

2. **I-cache invalidation clears every line** — each core's SYNCI, or CACHE I-cache Index Invalidate, Index Store Tag or Hit Invalidate, drives its own `icache_4kb` `i_invalidate`, which sweeps all 256 lines (256 cycles of uncached fetches). The address operand is ignored, and one core's SYNCI does not reach the other cores' caches
   - *Future:* Per-line hit invalidate; broadcast to the other cores for shared code

### Future Enhancements

FEAT-015 plan (agreed 2026-11-08; steps 1-6 and the step 8 fit done; the D-caches are on by default since 2026-11-21; step 7 open). Write-through L1 D-caches with snoop
invalidation: memory is always current and no cache holds dirty data, so coherency only needs
every store on the shared data bus to invalidate that line in every other cache.

| Step | Work | Check |
| --- | --- | --- |
| 4 (done) | `dcache_4kb` per core between the core and the data arbiter: direct mapped, 16-byte lines, block RAM like `icache_4kb`. Load hit costs one wait; a miss fills the line with its own 4-beat burst. Stores always go to the bus and update a cached copy by byte lane (no write allocate). SC, HPROT[3]=0 and out-of-window accesses bypass. CACHE D-cache invalidate operations clear it. Off by default until step 5 lands | Reference-model bench with wait states and mutants; core bench for sub-word, LWL/LWR, LL/SC |
| 5 (done) | Snoop: every write on the shared data bus clears its index in all I-caches and the other cores' D-caches; a fill that collides with a snoop is discarded. Valid bits moved from the tag RAMs to flip-flops, so a snoop never needs a RAM port (no dual-port RAMs) and invalidates take one cycle. Enabling the D-cache waits for step 8 | 4-core bench: spinlock producer/consumer, cross-core code writing; mutant with snooping off |
| 6 (done) | Bus-traffic and hit/miss counters (simulation probes; software-visible counters stay FEAT-026); measure. Results below | `make perf_report` |
| 7 | Shared L2 (about 32 KB, write-back) between the arbiters and SDRAM, only if step 6 shows SDRAM bandwidth is the limit | Reference-model bench, 4-core benches |
| 8 (done for steps 4-5) | Quartus fit after steps 4, 5 and 7 (LEs, M9K, 25 MHz timing) on the EP4CGX150 | 2026-11-08: fits and meets timing with the D-caches on; numbers under Measured EP4CGX150 Resource Utilization |

Out of scope: DMA writes from outside the complex are not snooped; software clears those lines with CACHE.

Step 6 results (2026-11-08, `make perf_report`; four cores; every bus beat's data phase given
LAT wait states; the bench has separate instruction and data memories, while the board shares
one SDRAM sequencer between them, so real contention is higher):

| Workload | LAT | Cycles, D-caches off | Cycles, D-caches on | Data-bus beats off / on |
| --- | --- | --- | --- | --- |
| W1 private arrays (sum 1 KB per core 4x, 64 stores) | 0 | 40,579 | 41,088 | 4,372 / 1,336 |
| W1 | 4 | 41,788 | 43,521 | 4,372 / 1,336 |
| W1 | 8 | 46,465 | 46,548 | 4,372 / 1,336 |
| W2 shared (coherency program) | 0 | 1,371 | 3,796 | 205 / 648 |
| W2 | 4 | 5,985 | 10,042 | 203 / 660 |
| W2 | 8 | 10,504 | 11,415 | 200 / 421 |

- The D-cache works as intended: in W1, 957 of each core's 1,024 loads hit (the misses are the
  array's 64 lines), and data-bus traffic falls 3.3x. At LAT 8 the uncached data bus is busy
  about 85% of the time (4,372 beats x 9 cycles of 46,465); cached, about 26%.
- Run time barely changes because instruction fetch dominates: each core makes about 3,250
  I-cache line hits in W1, and a hit costs about 9 cycles (instruction_memory fetches a line as
  four separate address and data phases, and the loop's taken branch starts a new line), so
  the cores run near 6 cycles per instruction whatever the data side does.
- Heavily shared data is slower with D-caches (W2: 2.8x at LAT 0, 1.1x at LAT 8): polling and
  LL/SC on lines other cores write turn into repeated 4-beat fills.
- Conclusion: an L2 (step 7) is not justified by these numbers; the fetch path is the next
  bottleneck. The D-caches pay off once the shared SDRAM is loaded.

FEAT-039 plan (proposed 2026-11-08): fast I-cache hits. Today a hit costs about 9 cycles per
line: `instruction_memory` reads the line from `icache_4kb` as four AHB beats (address phase,
then data phase, each), plus a tag-read wait on the first, and delivers nothing until all four
words are in its line buffer.

| Step | Work | Check |
| --- | --- | --- |
| 1 (done) | Baseline: `make fetch_cpi` (`fetch_cpi_tb.sv`, one core through `icache_4kb`) reports cycles per instruction for four kernels; results below | Numbers recorded here |
| 2 (done) | No wrong-path line fetch after a taken branch: today the fetch unit starts refilling the next sequential line before the branch redirects it, which evicts its one-line buffer, so a loop inside one line fetches two lines per iteration. Either hold the sequential refill until the branch in RD has resolved, or keep two lines | `make fetch_cpi` (K2 must need no line fetch per iteration), core refill/branch/exception benches, `icache_core_check`, `irq_check`, `coh_check` |
| 3 (done) | Line-wide hit path, beside the AHB port: the core presents the line address it needs (and whether it is cacheable) on a sideband; the I-cache data RAM becomes four 256 x 32 banks (same 4 M9K) so a whole line reads in one cycle; on a hit the line goes straight into the fetch line buffer the next cycle (2 cycles per line instead of 9), on a miss `instruction_memory` runs its AHB refill as today and the cache fills from it. Tops without an I-cache tie the sideband's hit input low and keep today's behaviour | `icache_check` (model extended to the wide path), `icache_core_check`, `icache_smc_check`, the core's refill/branch/exception benches (the fetch path's history: BUG-028, BUG-032), `irq_check`, `coh_check`, mutants; `perf_report` before/after |
| 4 (done) | Early restart on misses: deliver the requested word as soon as its beat arrives instead of after the whole line (miss latency on the board is dominated by SDRAM) | Same benches; `perf_report` at LAT 4/8 |
| 5 (done) | Quartus fit with FEAT-015 step 8 (one fit for both) | 2026-11-08: numbers under Measured EP4CGX150 Resource Utilization |

Step 1 baseline (2026-11-08, `make fetch_cpi`):

| Kernel | Instructions | CPI, latency 0 | CPI, latency 4 | I-cache line hits / misses |
| --- | --- | --- | --- | --- |
| K1 straight line (128 addiu, 8 passes) | 1,054 | 3.59 | 4.12 | 238 / 34 |
| K2 loop inside one line (1000x) | 4,005 | 5.99 | 6.00 | 1,998 / 3 |
| K3 loop across two lines (1000x) | 6,006 | 5.99 | 6.00 | 2,997 / 3 |
| K4 branch chain, one line per link (16 x 64) | 3,140 | 4.77 | 4.85 | 1,071 / 17 |

- A line hit costs about 9 cycles plus refill bookkeeping (K1: about 2.25 CPI from fetch alone).
- K2 should need no line fetch once its line is buffered, but `+TRACE` shows every iteration
  fetching the loop line (0x1240), the next line (0x1250, on the path the branch skips), then
  the loop line again: 24 cycles per 4 instructions. K3 fetches three lines per iteration
  where two would do. Step 2 removes that; step 3 then shrinks each remaining line fetch.

After step 2 (2026-11-08): `instruction_memory` defers a line refill while ID holds a branch or
jump whose delay slot is already fetched, and does not fetch in the redirect cycle unless the
PC is already the target.

| Kernel | CPI before, latency 0 / 4 | CPI after, latency 0 / 4 | I-cache line hits after |
| --- | --- | --- | --- |
| K1 straight line | 3.59 / 4.12 | 3.54 / 4.07 | 231 |
| K2 loop inside one line | 5.99 / 6.00 | 1.50 / 1.51 | 0 |
| K3 loop across two lines | 5.99 / 6.00 | 4.66 / 4.67 | 1,998 |
| K4 branch chain | 4.77 / 4.85 | 4.61 / 4.70 | 1,008 |

`make perf_report` after step 2: W1 (private data) takes 31,286 cycles with D-caches at
latency 0 (41,088 before) and 37,207 at latency 8 (46,548), and the D-caches now gain 15% at
latency 8 (43,524 without). W2 improved in five of six points; with D-caches off at latency 0
it took 2,921 cycles (1,371 before) with twice the data-bus beats, from more polling and
LL/SC retries in that race-sensitive program, not slower fetch.

After step 3 (2026-11-08): the core's fetch unit looks a missing cacheable line up on the
I-cache line port and loads the whole line in 2 cycles on a hit (`make fetch_cpi` prints both):

| Kernel | CPI, line port off (latency 0 / 4) | CPI, line port on |
| --- | --- | --- |
| K1 straight line | 3.54 / 4.07 | 1.82 / 2.35 |
| K2 loop inside one line | 1.50 / 1.51 | 1.51 / 1.51 |
| K3 loop across two lines | 4.66 / 4.67 | 2.00 / 2.01 |
| K4 branch chain | 4.61 / 4.70 | 2.05 / 2.13 |

`make perf_report`: W1 takes 15,572 cycles with D-caches at latency 0 (31,286 after step 2,
41,088 at the start), and at latency 8 the D-caches now save 42% (23,878 cycles against
41,324 without). W2 runs from uncached ROM and is unchanged.

After step 4 (2026-11-08): early restart on AHB refills. `make fetch_cpi` gains two
miss-path kernels, K5 (256 uncached straight-line instructions, every line a refill) and K6
(K3's loop run uncached), and a mutant without early restart:

| Kernel (line port on) | CPI without early restart (latency 0 / 4 / 8) | CPI with it |
| --- | --- | --- |
| K1 straight line | 1.82 / 2.35 / 2.88 | 1.71 / 2.23 / 2.75 |
| K5 uncached straight line | 3.28 / 7.23 / 11.34 | 2.53 / 6.55 / 10.58 |
| K6 uncached loop across two lines | 4.30 / - / 14.84 | 3.64 / - / 14.21 |

Without a line port (as in `mips32_1x1` and `mips32_1x2`), straight-line code goes from 3.54 to
2.77 CPI and the branch chain from 4.61 to 3.63. Hits are unchanged. In `make perf_report` W1
is unchanged; W2 is faster at latency 0 (2,182 cycles with D-caches off, against 2,888) but
slower at latency 8 (14,920 against 8,599): the per-core counters show the waiting cores
spinning faster through their uncached ROM polling loops (81 to 148 I-bus bursts each,
against 44 to 76) and so taking more of the shared instruction bus from the core doing the
work, whose own bursts are unchanged. Spin loops that run from the I-cache make no bus
traffic, so this is specific to polling from uncached code.

Board result (2026-11-19, QMTECH EP4CGX150 at 25 MHz, `qmtech_ep4cgx150/sw/src/fetchcpi.c`
built into the boot ROM with `make bit ROM_PROGRAM=fetchcpi`): the same kernels, generated in
SDRAM and timed with CP0 Count, each run twice (cold, then warm), with the 39-cycle call
overhead subtracted. Cores 1-3 sit in the stage-0 park loop in uncached boot ROM throughout.

| Kernel | Instructions | Cold CPI | Warm CPI | Simulation, warm (latency 0) |
| --- | --- | --- | --- | --- |
| K1 straight line (loop starts at a line boundary) | 1,051 | 4.25 | **1.51** | 1.71 |
| K2 loop inside one line | 4,003 | 1.56 | **1.49** | 1.51 |
| K3 loop across two lines | 6,003 | 2.03 | **1.99** | 2.00 |
| K4 branch chain | 2,115 | 3.62 | **2.93** | 2.05 |
| K5 straight line, uncached | 258 | 21.78 | 21.79 | 2.53 (10.58 at latency 8) |
| K6 loop across two lines, uncached | 603 | 29.00 | 29.00 | 3.64 (14.21 at latency 8) |

K1-K3 match simulation, so the line port and early restart work on hardware (FEAT-039 is
closed). The two remaining differences are explained (`FEAT-042`, closed 2026-11-21). The
explanation comes from `qmtech_ep4cgx150`'s `make fetchcpi_board_check`, which runs
`fetchcpi.c` in the full `fpga_top` with its SDRAM model and gives the board's cycle counts
(K4 warm 6,209, K5 5,618, K6 17,487 cycles):
- **K4 is a different kernel.** The board's K4 has two instructions per line
  (`beq`, `nop`); `fetch_cpi_tb`'s has three (`addiu`, `beq`, `nop`). Both cost about 6
  cycles per link (6.06 on the board, 6.2 in `fetch_cpi_tb` at latency 0), so a taken branch
  to another cached line costs the same on the board; only the CPI differs.
- **Uncached code pays the board's SDRAM latency.** `fpga_top`'s sequencer takes 19 CPU cycles
  for a word read (22 with a refresh): two halfword commands one after the other, each
  opening and closing a row in the 25 MHz SDRAM #1 controller. `fetch_cpi_tb +LAT=19` gives
  K5 21.67 and K6 28.74 CPI, against 21.79 and 29.00 on the board. The same latency makes a
  line refill cost about 80-90 cycles; a faster SDRAM path is `FEAT-043`.

Cores 1-3 are not involved: with them held in reset by run control, the board gives the
same cycle counts.

Early lookup of the next line (2026-12-19, mips32_1 rev 7.73): the fetch unit has a second line
buffer and asks for the next line while it delivers word 2 of this one. Simulation, line port on,
latency 0:

| Kernel | CPI before | CPI after |
| --- | --- | --- |
| K1 straight line (with its cold first pass) | 1.71 | 1.29 |
| K2 loop inside one line | 1.51 | 1.50 |
| K3 loop across two lines | 2.00 | 1.34 |
| K4 branch chain | 2.05 | 2.03 |
| K5 uncached straight line | 2.53 | 2.53 |
| K6 uncached loop across two lines | 3.64 | 1.37 (both lines stay buffered) |

`make fetch_cpi` requires K1 under 1.40 and no line reload per pass in K3; mutants without the
early lookup (`+MUT_NO_NEXT`) and without its backward-branch hint (`+MUT_NO_HINT`) must fail.
Not yet fitted or run on the EP4CGX150; the board figures above are from before it.

Not planned: overlapping AHB address and data phases on the miss path. The board's SDRAM
bridge serves one transaction at a time (two 16-bit commands per word), so it would gain
little there.

Other:
- Performance counters per core: done (FEAT-026, 2026-11-21). Each core's CP0 has two
  MIPS32 PerfCtl/PerfCnt pairs (see the `mips32_1` README). `mips32_1x4` drives the core's
  `perf_ext` events 4-7 from its caches and the shared bus: 4 = I-cache line fills
  (`icache_4kb.o_fill_start`), 5 = D-cache load misses and 6 = D-cache load hits
  (`dcache_4kb.o_load_miss` / `o_load_hit`, 0 while `DCACHE_ENABLE = 0`), 7 = another
  core's store on the shared data bus (the snoop).
- Cache discovery: done (FEAT-044, 2026-11-21). Each core's Config1 reports both L1
  caches (`L1_CONFIG1`: 256 sets, 16-byte lines, direct mapped; no D-cache fields while
  `DCACHE_ENABLE = 0`), through `mips32_1`'s `ICACHE_CFG`/`DCACHE_CFG` parameters.
  Config.K0 = 2 makes kseg0 uncached for that core's fetches and loads.
- JTAG debug: bus access, per-core hold and fetch samples done (`HW-017`, 2026-12-01; see
  [JTAG Debug](#jtag-debug)). Not done: halting a core in place, single-step, breakpoints
  and register access (a debug mode in `mips32_1`, or MIPS EJTAG behind a TAP that
  OpenOCD and GDB can drive).

---

## Build & Simulation

```bash
# Navigate to unit directory
cd iadtm_ip/units/cpu/mips32_1x4

# Clean build artifacts
make clean

# Run wrapper-level integration simulation
make verilator_all

# Check the interrupt controller alone, then four cores through it
make irq_ctrl_check
make irq_check

# JTAG debug (HW-017): the data-bus arbiter, then the debug block with four cores
make arbiter_n_check
make debug_check

# Lint with Verilator
make verilator_lint

# Synthesize with LibreLane
make librelane_synth

# Place and route with LibreLane
make librelane

# Show help
make help
```

---

## References

- **MIPS32 ISA:** mips32_1 core documentation (../mips32_1/README.md)
- **AHB Protocol:** ARM AMBA AHB-Lite Specification
- **EP4CGX150 FPGA:** Altera Cyclone IV GX Datasheet (cv_51002.pdf)
- **Cache Design:** Princeton ELE475 Cache Notes, CPU Architecture references

---

## Design Gates

The staged build ladder below records how this quad-core complex is brought up,
gate by gate — the same framework used across the `iadtm_ip` CPU family. The
per-core ISA is inherited from the fully-verified [`mips32_1`](../mips32_1/README.md)
core; the gates here track *integration* work. Every passed gate stays listed and
is marked **Complete**; pending gates and the enhancements from
[Future Work](#future-enhancements) form the Roadmap Ladder.

### Staged Design Gates

- Gate 0 — complex top-level and external interface (per-core AHB masters, EP4CGX150 integration ports; [Integration & Usage](#integration--usage)). **Complete.**
- Gate 1 — multi-core aggregation (4× `mips32_1` cores + 4→1 AHB arbiter; [Architecture](#architecture)). **Complete.**
- Gate 2 — per-core instruction-cache subsystem (4 KB I-cache). **Complete** in simulation (block-RAM direct-mapped cache; `make icache_check`, `make icache_core_check`, `make icache_smc_check`); M9K inference confirmed by the 2026-11-07 fit.
- Gate 3 — reset / boot sequence bring-up ([Boot Sequence](#boot-sequence)). **Complete** (structural).
- Gate 4 — verification baseline (all four instruction clients serviced; grant/address held through wait states). **Complete** (`make verilator_all`; last run with `mips32_1` rev 7.21, 2026-11-24, 11 checks).
- Gate 5 — EP4CGX150 synthesis, fit, assembly, and STA closure. **Complete** (100,849 LEs; worst setup +4.709 ns, worst hold +0.087 ns; 2026-11-07).
- Gate 6 — FPGA bring-up on EP4CGX150. **In progress**: stage-0 boots and echoes, and `dctest` and `fetchcpi` pass on the board; Linux has not been booted.
- Gate 7 — per-core interrupt control and IPIs (`FEAT-003`). **Complete** in simulation (`make irq_ctrl_check`, `make irq_check`); not run on hardware.
- Gate 8 — JTAG debug (`HW-017`). **Complete** in simulation (`make arbiter_n_check`, `make debug_check`) and in the GX150 fit (2026-12-01: 104,300 LEs, timing met); not run on hardware.

### Completed Gates

- Gate 0 — complex top-level and external interface. **Complete.**
- Gate 1 — multi-core aggregation (4→1 arbiter). **Complete.**
- Gate 3 — reset / boot sequence (structural). **Complete.**
- Gate 2 — per-core instruction-cache subsystem. **Complete.**
- Gate 4 — wrapper-level four-client fairness and wait-state regression. **Complete.**
- Gate 5 — EP4CGX150 Quartus implementation and timing closure. **Complete.**
- Gate 7 — per-core interrupt control and IPIs (simulation). **Complete.**
- Gate 8 — JTAG debug (simulation and fit). **Complete.**

### Roadmap Ladder

- Gate 6 — EP4CGX150 FPGA bring-up.
- Enhancement gates (see [Future Work](#future-enhancements)): shared L2, and halt/step/register access over JTAG.

---

## Routed Layout on Nangate45

![mips32_1x4 routed on Nangate45: the whole die and a close-up](doc/mips32_1x4_layout_nangate45.png)

The four-core complex, **with its caches cut down**, placed and routed on 2026-12-23 with
OpenROAD-flow-scripts (commit `2f6e9c9bd`) and the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 1298 x 1298 µm |
| Cells, without fill and tap cells | 358,421 (36,385 sequential) |
| Cell area, without fill and tap cells | 635,006 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | -17.14 ns (**misses 10 ns**) |
| Worst hold slack | -0.015 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 33 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

**The caches are not real here.** All 28 cache memories (data and tags) are cut to one row each, so
the cache storage is missing from the picture and the size, and the timing does not cover the real
caches. At full size they come to about 300,000 flip-flops, which would need roughly 50 GB of memory
to route; the machine has 31 GB. Nangate45's RAM blocks have a single port, and the caches read and
write at once.

Hold is missed by up to 0.015 ns at 8 endpoints; it was not repaired after routing.

Timing repair was cut short (only the worst path), so a longer run could do better.

The FPU is not the limit: with the paths into and out of it left out, the worst slack is -17.13 ns,
from `ex_pgpr_rd` to a CP0 watch register in core 3.

---

## Revision History

| Date | Change | Engineer |
| --- | --- | --- |
| 2026-12-27 | `DATA_IDLE_READY` (`mips32_1x4_irq_ctrl`'s `IDLE_READY`), set by `asic_top` only: the cores' `HREADY` no longer waits for the interrupt registers' address decode, the slowest path of the routed ASIC layout. No clocks change. Yosys proves by induction, on the interrupt control, the ASIC's decoder and its AXI fabric select, that the port is ready outside a data phase, where the setting makes the only difference; an assertion watches it in simulation. `irq_ctrl_check` runs both settings; with 0 the logic is as before. | Kyle D. Gilsdorf |
| 2026-12-25 | `FP_COMPARE_PIPE` passes to every core as `FP_CMP_STAGE` (mips32_1 README rev 7.94); `asic_top` sets it and `PIPES=1` includes it. `perf_report` with `PIPES=1` counts the same clocks as before (its programs use no FP). | Kyle D. Gilsdorf |
| 2026-12-24 | The instruction arbiter is `ahb_n_to_1_arbiter` with `NUM_MASTERS = NUM_CORES` (it was `ahb_4_to_1_arbiter`, which needs four cores), so the complex builds with 2 or 3 cores; at four the arbiter is cycle-for-cycle the same (`arbiter_n_check`). Verilator 5.052 at four cores: `verilator_lint` (no new warnings), `arbiter_n_check`, `coh_check`, `irq_check`, `run_check`, `debug_check`, `icache_core_check`, `dcache_core_check`, `icache_smc_check`, `opts_check` pass. With `NUM_CORES = 2` it runs on the A-E4GX75 (its README, **Two cores**); not run here at two cores. | Kyle D. Gilsdorf |
| 2026-12-24 | `dcache_4kb` parameter `HIT_PIPE` (here `DCACHE_HIT_PIPE`): the tag compare and the word read are registered; `TLB_WRITE_PIPE` (mips32_1 README rev 7.92) passes to every core. `asic_top` sets both and `PIPES=1` includes them. Yosys proves `dcache_4kb` unchanged with 0. `dcache_check` runs with either setting, and an assertion watches that no request comes in the clock that updates a store's line. `perf_report` with `PIPES=1`, against the same without these two: W1 7.7, 5.6 and 4.2% more clocks at latencies 0, 4 and 8, W2 5.8, 7.2 and 1.6%. | Kyle D. Gilsdorf |
| 2026-12-24 | `icache_4kb` parameter `HIT_PIPE` (here `ICACHE_HIT_PIPE`), and `ADDRESS_PIPE` (mips32_1 README rev 7.87) passes to every core; `asic_top` sets both. `PIPES=1` runs this unit's checks on RTL with them on, as `sim-caches` now does. `icache_check` adds a snoop and an invalidate in the clocks before a hit is known. `fetch_cpi` with `PIPES=1`: 2.3% more clocks at worst with the line port (straight-line code that misses) and 9% without it. | Kyle D. Gilsdorf |
| 2026-12-23 | `MULTIPLY_PIPE` (mips32_1 README rev 7.86) passes to every core; `asic_top` sets it. | Kyle D. Gilsdorf |
| 2026-12-23 | Routed layout on Nangate45 with all 28 cache memories cut to one row: picture, size and timing (misses 10 ns by 17.14 ns at the typical corner, with timing repair cut short; hold missed by up to 0.015 ns at 8 endpoints). No RTL change. | Kyle D. Gilsdorf |
| 2026-12-19 | Early lookup of the next fetch line (mips32_1 README rev 7.73); `fetch_cpi` checks it, with two more mutants, and `+MUT_NO_DEFER` now runs on the build without the line port, as two buffers hide it. | Kyle D. Gilsdorf |
| 2026-12-19 | FEAT-051: `SMALL_PAGES` (1 KB TLB pages) and `TLB_ENTRIES` (16 or 32) pass to every core; `opts_check` reads Config3.SP and Config1.MMUSize. | Kyle D. Gilsdorf |
| 2026-12-16 | FEAT-086: EJTAG TAP chain ports `ej_*` through the cores; the GX150 top and the benches tie `ej_trst_n` low. | Kyle D. Gilsdorf |
| 2026-12-16 | FEAT-051: parameters `SHADOW_SETS`, `BIG_ENDIAN`, `EJTAG` and `MIPS16` pass to every core, and ports `nmi`, `soft_reset` and `dint` (one bit per core) replace the tie-offs; the GX150 top and the benches tie them to 0. New `mips32_1x4_opts_tb` (`make opts_check`, 24-25 checks at `OPTS` 0 and 1, `WAITS` 0 and 3); seven wrapper mutants fail it. | Kyle D. Gilsdorf |
| 2026-12-08 | `mips32_1x4_tb`'s wait-state check now drops `i_HREADY` on a falling edge and checks the address and grant on falling edges. It had set `i_HREADY` low just after a rising edge, so whether the arbiter saw it high or low at that edge depended on process order: Questa 2021.1 let the grant move and the bench stopped with "instruction grant changed while stalled" (`VER-061`). `make questa_all` and `make verilator_all` pass; `ahb_4_to_1_arbiter` changed to ignore `s_HREADY` still fails the check. | Kyle D. Gilsdorf |
| 2026-12-07 | Documentation accuracy pass: the overview, hierarchy and feature table list the per-core D-caches and CP1; the pipeline is IF/ID/RD/EX/WB; the memory map separates the complex's own window from the GX150 system map (16 KB boot ROM at `0x1FC0_0000`, APB slots `0x1000_0000`–`0x1000_01FF`); the reset vector is `0xBFC0_0000`; `boot_rom_ahb` is instantiated by the board, not here; the FPGA integration notes describe `fpga_top.sv` as built; the resource notes and FEAT-015 status follow `DCACHE_ENABLE = 1`; Gate 6 is in progress and Gates 2, 7 and 8 are listed as complete. | Kyle D. Gilsdorf |
| 2026-12-05 | `cpu/fpu_integration`: per-core FPU chosen (no shared FPU, no arbitration). New parameter `FPU_ENABLE` (default `4'b1111`) passes each core's `mips32_1` `FPU_ENABLE`. New `mips32_1x4_fpu_tb` (`make fpu_check`, 23 checks at `WAITS` 0 and 3) passes; `run_check` passes unchanged. | Kyle D. Gilsdorf |
| 2026-12-01 | `HW-017`: JTAG debug. New `mips32_1x4_debug` (parameter `DEBUG_ENABLE`, default 0; ports `dbg_*` for a virtual JTAG node): system-bus reads and writes as data-bus master `NUM_CORES`, a per-core debug hold that also stops core 0, and per-core fetch-address samples. The data bus moves to the new `ahb_n_to_1_arbiter`, proved cycle-equivalent to `ahb_4_to_1_arbiter` at four masters (`make arbiter_n_check`); the snoop source widens with it, so every D-cache snoops the debugger's stores. Host tool in `host/`. New `make debug_check` (34 checks at three settings; D- and I-cache snoop mutants caught). The GX150 board enables it (node 0) and its `crt0.S` honours `START_PC[0]`. `irq_check`, `run_check`, `perf_report`/`coh_check`, `verilator_all`, `dcache_core_check`, `icache_core_check`, `icache_smc_check` and `verilator_arbiter_phase_smoke` pass unchanged. GX150 fit (Quartus 18.0): 104,300 LEs (+1,205: debug block 551, data arbiter 728, SLD hub 132), worst setup +5.743 ns, worst hold +0.104 ns, every corner passes. Not yet run on the board. | Kyle D. Gilsdorf |
| 2026-11-21 | `FEAT-044` closed: each core's PRId, Config and Config1 read real values (`mips32_1` README rev 7.18). `mips32_1x4` passes its L1 geometry to the cores' Config1 (`L1_CONFIG1`, D-cache fields 0 while `DCACHE_ENABLE = 0`). Config.K0 = 2 makes kseg0 uncached. Checked on the GX150 by `sw/src/perfcnt.c` P10-P11. | Kyle D. Gilsdorf |
| 2026-11-21 | `FEAT-026` closed: per-core performance counters. Each core's CP0 gains PerfCtl0/PerfCnt0 and PerfCtl1/PerfCnt1 (`mips32_1` README rev 7.17). `mips32_1x4` drives events 4-7: `icache_4kb` gains `o_fill_start`, `dcache_4kb` gains `o_load_hit` and `o_load_miss`, and event 7 is another core's store on the shared data bus. Checked on the GX150 by `sw/src/perfcnt.c`, in simulation (`make perfcnt_board_check`) and on the board. | Kyle D. Gilsdorf |
| 2026-11-21 | `FEAT-042` closed. `qmtech_ep4cgx150`'s new `make fetchcpi_board_check` reproduces the board's `fetchcpi` cycles in simulation. The K4 gap comes from the two benches using different kernels (about 6 cycles per link in both). Uncached code pays `fpga_top`'s 19-cycle SDRAM word read (`fetch_cpi_tb +LAT=19` matches the board within 1%). Faster SDRAM transactions are now `FEAT-043`. | Kyle D. Gilsdorf |
| 2026-11-21 | `DCACHE_ENABLE` defaults to 1 (the D-caches are on), after the board test below; `mips32_1x4_tb`, `mips32_1x4_irq_tb` and `mips32_1x4_run_tb`, which take the default, now run with them on. `verilator_all`, `boot_rom_check`, `icache_core_check`, `icache_smc_check`, `dcache_check`, `dcache_core_check`, `coh_check`, `irq_check`, `run_check` and `fetch_cpi` pass; the EP4CGX150 default build boots stage-0 with them on. | Kyle D. Gilsdorf |
| 2026-11-21 | `FEAT-015` board test: the EP4CGX150 with `DCACHE_ENABLE = 1` (111,040 LEs, 73 M9K, CPU setup +5.808 ns, hold +0.100 ns) runs `qmtech_ep4cgx150/sw/src/dctest.c` on all four cores and passes, three runs out of three. 64-line loops from the ROM: warm cached LW 2,193 cycles (8.56 per load, loop included), cold 7,316, uncached 6,506; the board matches simulation (`make dcache_board_check`: 2,193 / 7,353 / 6,509) within 1%. `DCACHE_ENABLE` still defaults to 0. | Kyle D. Gilsdorf |
| 2026-11-19 | Run control: `mips32_1x4_irq_ctrl` gains `START_PC[n]` (`0x80 + 4n`) and `CORE_RUN` (`0xC0`) and drives `o_core_run`, which gates each core's reset; new parameter `CORE_RUN_RESET` (default all cores run, as before; GX150 `4'b0001`). New `make run_check`; `irq_ctrl_check` models and checks the new registers. Removes the "no per-core start control" limitation. |
| 2026-11-19 | `FEAT-039` board test (closed): `qmtech_ep4cgx150/sw/src/fetchcpi.c` runs the `fetch_cpi` kernels on the EP4CGX150; warm cached CPI 1.51 / 1.49 / 1.99 for K1-K3 matches simulation. The branch chain (2.93 against 2.05) and uncached code (22-29 CPI) are slower than simulated (`FEAT-042`). Results under Future Enhancements. |
| 2026-11-08 | Quartus fits for FEAT-015 step 8 and FEAT-039 step 5 (EP4CGX150, D-caches off and on): 105,987 / 110,817 LEs, 52 / 72 M9K, CPU-clock setup slack +6.605 / +6.685 ns; the D-caches fit and cost no timing. `icache_4kb`'s bank loop now declares its genvar outside a generate block: Quartus 18 rejected the inline form that Verilator accepts. `DCACHE_ENABLE` still defaults to 0. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-039` step 4: early restart on AHB refills (mips32_1 README rev 7.7); the branch defer also covers a taken branch waiting in RD. `fetch_cpi` gains uncached kernels K5 and K6, a check that K5 stays under 2.9 CPI at latency 0, and mutant `+MUT_NO_EARLY`. Uncached straight-line code 3.3 to 2.5 CPI. W2 at latency 8 is slower: spinning cores polling from uncached ROM take more of the shared instruction bus. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-039` step 3: I-cache line port. `icache_4kb` splits its data into four banks and answers a whole-line lookup the next cycle; each core in `mips32_1x4` uses it (`LINE_PORT = 1`, mips32_1 README rev 7.6). Straight-line code 3.5 to 1.8 cycles per instruction; W1 twice as fast again. `icache_check` adds T11 (line port) with random lookups and mutant `+MUT_LINE_NO_VALID`; `fetch_cpi` measures with and without the port. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-039` step 2: no wrong-path line refill after a taken branch (mips32_1 README rev 7.5). A loop inside one line runs at 1.5 cycles per instruction instead of 6; W1 runs 24% faster. `make fetch_cpi` now requires that loop to need no I-cache fetch and runs a mutant without the defer. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-039` step 1: new `make fetch_cpi` (`fetch_cpi_tb.sv`): cycles per instruction of four fetch kernels through `icache_4kb` (baseline under Future Enhancements). It found that a taken branch makes the fetch unit refill the next sequential line first, so a loop inside one line fetches two lines per iteration (6 CPI); plan step 2 added for it. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-015` step 6: measured with simulation probes (`mips32_1x4_perf_probe.svh`), a private-data workload (`mips32_1x4_perf_tb.sv`) and the coherency program, D-caches on and off, bus latency 0/4/8 (`make perf_report`; results under Future Enhancements). The D-cache cuts data-bus beats 3.3x in W1, but run time is set by instruction fetch (about 9 cycles per I-cache line hit), so the L2 (step 7) is not justified yet. `coh_tb` gains `+LAT=n`. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-015` step 5: snooping. `w_snoop` (a store accepted on `d_*`, the event that clears LL reservations) clears its index in every `icache_4kb` and in the other cores' `dcache_4kb`; a fill that sees a snoop of its line, or an invalidate, does not validate it. Both caches keep valid bits in flip-flops (no 256-cycle sweep). The arbiter gains `s_master`. `dcache_4kb` now passes stores and uncached requests straight to the arbiter, so an SC commits only once it has the bus (and stores lost their wait state). New `make coh_check` (four cores, D-caches on and off); `icache_check` and `dcache_check` gain snoop tests and mutants. Two `data_memory` LL/SC faults fixed (mips32_1 README rev 7.4). `DCACHE_ENABLE` stays 0 until the fit. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-015` step 4: new `dcache_4kb`, a per-core 4 KB write-through D-cache between each core and the data arbiter; `mips32_1x4` parameter `DCACHE_ENABLE` (default 0, which builds it as wires) until snooping lands. Load hits return with no wait; misses fill the line with four beats; stores are forwarded with one wait and update a cached line by byte lane, or drop it for an unaligned word store (BUG-038); uncached stores in the window keep cached lines current. Each core's CACHE D-cache invalidate operations clear its D-cache. New `make dcache_check` (reference model, 15,000+ checks, three mutants) and `make dcache_core_check` (differential, real cores). | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-015` step 3: `icache_4kb` caches a burst only if HPROT[3] (cacheable) is set as well as the address being in the SDRAM window; the core now drives HPROT[3] from its MMU (kseg0 and mapped pages with N=0), so kseg1 fetches of SDRAM are no longer cached. `icache_check` gains T4b (uncached bursts on a valid line are forwarded, uncached misses do not fill). `icache_smc_check` boots through two TLB entries (N=1 and N=0) and kseg1 and checks HPROT[3] on every fetch and store; a mutant forcing it high must fail. | Kyle D. Gilsdorf |
| 2026-11-08 | `FEAT-015` step 2: each core's SYNCI and CACHE I-cache invalidate operations drive its `icache_4kb` `i_invalidate` (the top tied it to 0). New `make icache_smc_check`: a core rewrites a cached line with a store, runs SYNCI or CACHE, and must run the new instruction and refetch the line; with `i_invalidate` tied off it must fail. The core's fetch line buffer is cleared by the same pulse but not covered: that needs a jump back into the running line, which BUG-032 loses. | Kyle D. Gilsdorf |
| 2026-11-07 | **Closed FEAT-003:** new `mips32_1x4_irq_ctrl` gives each core an external-line mask and status, and 8 IPI message bits on HW4 (`make irq_ctrl_check`, `make irq_check`; 31 of 31 mutants caught). `ahb_4_to_1_arbiter` drove `s_HWDATA` from the next grant instead of the data-phase owner, so a store accepted while another core requested wrote that core's bus value (zero); it now follows the owner, and the arbiter's reset is synchronous. The bench also found four `mips32_1` faults, fixed there. A full fit closes timing and confirms the I-cache's M9K inference. | Kyle D. Gilsdorf |
| 2026-11-04 | `FEAT-015` step 1: `icache_4kb` rewritten as a direct-mapped 4 KB block-RAM cache (16-byte lines, valid bits in the tag RAM, reset and invalidate sweeps, fills validated only after all four words). New `hvl/icache_4kb_tb.sv` (`make icache_check`) and `hvl/icache_core_tb.sv` (`make icache_core_check`). | Kyle D. Gilsdorf |
| 2026-11-01 | **Closed BUG-026:** the CPU instruction master holds each refill beat through HREADY acceptance; the data master presents HWDATA and samples HRDATA in the following data phase. The GX150 boot bench now uses the normal arbiter for single-core runs. The all-core run reports no wrong instruction words; execution remains blocked by BUG-028 and BUG-029. | Kyle D. Gilsdorf |
| 2026-10-30 | `FEAT-014`: `boot_rom_ahb` reads synchronously into a register with no reset, so Quartus maps it to M9K (16 blocks at the GX150's 16 KB); the old RTL's address register had an asynchronous reset and a combinational read, which Quartus built in logic. New `hvl/boot_rom_ahb_tb.sv`, its fixture `hvl/boot_rom_ahb_tb.hex`, and `make boot_rom_check` (reference model, 4 K and 16 K words, 11 of 11 mutants caught). Corrected the I-cache claims: `icache_4kb` has been a passthrough since `7ccc556b`, so Gate 2 is pending and the block-RAM I-cache belongs to `FEAT-015`. | Kyle D. Gilsdorf |
| 2026-08-05 | Added held round-robin arbitration and four-client regression; completed EP4CGX150 fit and timing closure. | Kyle D. Gilsdorf |
| 2026-07-03 | Initial RTL version; quad-core top, arbiters, I-caches | Kyle D. Gilsdorf |
| | Created mips32_1x4 unit in IADTM IP library | |
| | Integrated with EP4CGX150 FPGA (in progress) | |
