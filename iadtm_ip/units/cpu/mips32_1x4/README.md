# mips32_1x4 — Quad-Core MIPS32 CPU Complex

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Version:** 1.0 (Initial RTL)  
**Date:** 2026-07-03  
**Status:** RTL, wrapper integration simulation, and EP4CGX150 implementation complete; hardware bring-up pending

---

## Overview

`mips32_1x4` is a quad-core (4×) MIPS32 Release 1 CPU complex designed for FPGA SoCs. It aggregates four independent `mips32_1` 5-stage in-order scalar pipelines behind:

- **Per-core `icache_4kb` slot** — an AHB passthrough with no storage today: the 4-way logic cache it held was removed in `892b1355` after overflowing the EP4CGX150, and a block-RAM I-cache is tracked with `FEAT-015`
- **Shared AHB instruction and data arbiters** (held round-robin grants)
- **Unified clock domain** with flexible reset
- **Broadcast interrupt delivery** (6 interrupt lines to all cores)

This unit is intended for multi-core FPGA research, embedded Linux SoCs, and heterogeneous compute systems.

---

## Architecture

### Top-Level Hierarchy

```
mips32_1x4 (top)
├── mips32_1[0]  (core 0, instruction port)
├── icache_4kb[0]
├── mips32_1[1]  (core 1, instruction port)
├── icache_4kb[1]
├── mips32_1[2]  (core 2, instruction port)
├── icache_4kb[2]
├── mips32_1[3]  (core 3, instruction port)
├── icache_4kb[3]
├── ahb_4_to_1_arbiter (instruction bus)
└── ahb_4_to_1_arbiter (data bus)
```

### Key Features

| Feature | Value |
|---------|-------|
| **Cores** | 4× mips32_1 (MIPS32 Release 1) |
| **Pipeline** | 5-stage (IF/ID/EX/MEM/WB) per core |
| **I-Cache** | 4KB per core (128 lines × 32 bytes) |
| **Bus Arbitration** | Round-robin; grant held through AHB wait states |
| **Instruction Bus** | Unified 32-bit AHB master port |
| **Data Bus** | Unified 32-bit AHB master port |
| **Interrupts** | 6 hardware lines (broadcast) |
| **Clock** | Single unified domain |
| **Reset** | Active-low asynchronous reset (async to clock) |

### Memory Map (Per-Core View)

| Address Range | Size | Purpose | Notes |
|---|---|---|---|
| 0x0000_0000 — 0x0FFF_FFFF | 256 MB | SDRAM (cacheable) | Shared by all cores |
| 0x1000_0000 — 0x1000_00FF | 64 B | Peripherals | Core-specific window |
| 0x1FC0_0000 — 0x1FCF_FFFF | 64 KB | Boot ROM | Shared by all cores |
| 0x1FFE_0000 — 0x1FFE_000F | 16 B | CPU Control Regs | One per core (future) |

### Boot Sequence

1. **All cores reset** → Program counter = 0x1FC0_0000 (boot ROM)
2. **CPU0 fetches bootloader** → Sets up virtual memory, enables CPU1-3 via control register
3. **CPU1-3 execute spin-loop** → Wait for CPU0 to write their PC (future: interrupt-driven wake-up)
4. **CPU1-3 resume from boot ROM** → Execute their payload at released PC

---

## Files & Components

### HDL (`hdl/`)

| File | Purpose | Lines |
|------|---------|-------|
| **mips32_1x4.sv** | Top-level quad-core wrapper with generate loops for core instantiation | ~200 |
| **ahb_4_to_1_arbiter.sv** | Held round-robin 4-to-1 AHB arbiter | ~150 |
| **icache_4kb.sv** | Per-core I-cache slot; an AHB passthrough with no storage | ~55 |
| **boot_rom_ahb.sv** | AHB-Lite boot ROM (`DEPTH_WORDS` x 32, `$readmemh` image); synchronous read, so it maps to M9K | ~90 |
| **boot_rom.hex** | Stage-0 image, written by the GX150 board's `make bootrom_sync` (generated; not tracked) | — |

### Build (`inc/`)

| File | Purpose |
|------|---------|
| **mips32_1x4_filelist.mk** | Verilog file list and dependencies (includes mips32_1 core filelist) |

### Testbench (`hvl/`)

| File | Status |
|------|--------|
| **mips32_1x4_tb.sv** | Directed four-client fairness, reset, and AHB wait-state regression |
| **boot_rom_ahb_tb.sv** | `boot_rom_ahb` against a reference model that reads the image itself: sequential fetches, holds through IDLE/BUSY/deselect/reset, top word and wrap, ignored writes, 20,000 random cycles. `make boot_rom_check` runs it at 4 K and 16 K words on the fixture and, when it exists, on `hdl/boot_rom.hex` |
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
    
    // Interrupts (broadcast)
    .hw_irq     (hw_irq[5:0])
);
```

### FPGA Integration (EP4CGX150)

In `fpga_top_multicore.sv`:

1. Replace single-core `mips32_1` instantiation with `mips32_1x4`
2. Connect instruction and data buses to the shared SDRAM arbiter (now handles 4 cores instead of 1)
3. Update boot ROM to support staggered boot (CPU0 releases CPU1-3 after initialization)

---

## Performance Characteristics

### Measured EP4CGX150 Resource Utilization

Quartus Prime 18.0 fit completed on 2026-08-05 as part of the full EP4CGX150 board design.

| Resource | Current Design | EP4CGX150 Utilization |
| --- | --- | --- |
| **Logic Elements** | 83,311 | 56% |
| **Registers** | 29,391 | 19% |
| **Block Memory Bits** | 0 | 0% |
| **9-bit Multiplier Elements** | 76 | 11% |

The boot ROM has been block RAM since `FEAT-014` (2026-10-30): `boot_rom_ahb` reads its
array at the address-phase clock edge into a register with no reset, which Quartus infers as
an M9K ROM. At the board's 16 KB a scratch fit of the full design takes 16 M9K blocks
(131,072 bits) and 96,078 LEs, 500 fewer than the same build with the old logic ROM. No
cache structure is implemented in logic (`icache_4kb` is a passthrough).

---

## Known Limitations & Future Work

### Current Limitations

1. **Single Interrupt Line** — Broadcast interrupts only; no per-core interrupt controller
   - *Workaround:* Poll status register in each core's ISR
   - *Future:* Add per-core interrupt mask/pending registers

2. **Cache Coherency** — No cache coherency protocol; software responsible for cache invalidation
   - *Workaround:* Declare shared data as non-cacheable (HPROT[2]=0)
   - *Future:* Implement snoop-based or directory-based coherency

3. **No Instruction Cache** — `icache_4kb` passes every fetch through, so all four cores'
   SDRAM fetches contend in the 4-to-1 instruction arbiter
   - *Future:* A per-core I-cache in block RAM (`FEAT-015`)

4. **Instruction Fetch Returns Wrong Words** (`BUG-026`) — `mips32_1`'s refill beats do not
   wait for `HREADY`, and `ahb_4_to_1_arbiter` grants a cycle after a request, drops the grant
   after each transfer and hands every master the shared `HRDATA`. Beats 1-3 of each 16-byte
   line return beat 0's word even with one core, and with four cores fetching every core
   takes the same words. Shown in the GX150 board's `make stage0_boot_check_cpu` (`+CORES=f`).

### Future Enhancements

- Per-core L1 I-cache in block RAM (`icache_4kb` is a passthrough today)
- Per-core L1 D-cache (currently writes bypass to SDRAM)
- Shared L2 cache (reduces SDRAM bandwidth pressure)
- Hardware coherency for multi-threaded workloads
- Per-core interrupt controller (IPC register block)
- Performance counters per core
- JTAG debug interface

---

## Build & Simulation

```bash
# Navigate to unit directory
cd iadtm_ip/units/cpu/mips32_1x4

# Clean build artifacts
make clean

# Run wrapper-level integration simulation
make verilator_all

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
- Gate 2 — per-core instruction-cache subsystem (4 KB I-cache). **Pending**: the logic-built cache was replaced with a passthrough in `892b1355`; a block-RAM cache is `FEAT-015`.
- Gate 3 — reset / boot sequence bring-up ([Boot Sequence](#boot-sequence)). **Complete** (structural).
- Gate 4 — verification baseline (all four instruction clients serviced; grant/address held through wait states). **Complete** (`make verilator_all`, 2026-08-05).
- Gate 5 — EP4CGX150 synthesis, fit, assembly, and STA closure. **Complete** (83,311 LEs; worst setup +4.248 ns, worst hold +0.166 ns; 2026-08-05).
- Gate 6 — FPGA bring-up on EP4CGX150 (in progress). **Pending**.

### Completed Gates

- Gate 0 — complex top-level and external interface. **Complete.**
- Gate 1 — multi-core aggregation (4→1 arbiter). **Complete.**
- Gate 3 — reset / boot sequence (structural). **Complete.**
- Gate 4 — wrapper-level four-client fairness and wait-state regression. **Complete.**
- Gate 5 — EP4CGX150 Quartus implementation and timing closure. **Complete.**

### Roadmap Ladder

- Gate 2 — per-core 4 KB instruction caches in block RAM (`FEAT-015`).
- Gate 6 — EP4CGX150 FPGA bring-up.
- Enhancement gates (see [Future Work](#future-enhancements)): per-core L1 D-cache, shared L2, cache coherency, per-core interrupt controller, performance counters, and a JTAG debug interface.

---

## Revision History

| Date | Change | Engineer |
| --- | --- | --- |
| 2026-10-30 | `FEAT-014`: `boot_rom_ahb` reads synchronously into a register with no reset, so Quartus maps it to M9K (16 blocks at the GX150's 16 KB); the old RTL's address register had an asynchronous reset and a combinational read, which Quartus built in logic. New `hvl/boot_rom_ahb_tb.sv`, its fixture `hvl/boot_rom_ahb_tb.hex`, and `make boot_rom_check` (reference model, 4 K and 16 K words, 11 of 11 mutants caught). Corrected the I-cache claims: `icache_4kb` has been a passthrough since `892b1355`, so Gate 2 is pending and the block-RAM I-cache belongs to `FEAT-015`. | Kyle D. Gilsdorf |
| 2026-08-05 | Added held round-robin arbitration and four-client regression; completed EP4CGX150 fit and timing closure. | Kyle D. Gilsdorf |
| 2026-07-03 | Initial RTL version; quad-core top, arbiters, I-caches | Kyle D. Gilsdorf |
| | Created mips32_1x4 unit in IADTM IP library | |
| | Integrated with EP4CGX150 FPGA (in progress) | |
