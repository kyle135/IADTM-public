# mips32_1x1 — Single-Core MIPS32 CPU Complex

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [CERN-OHL-P-2.0](../../../../LICENSE)

---

`mips32_1x1` is the single-core member of the MIPS32 complex family: one
[`mips32_1`](../mips32_1/README.md) core whose AHB-Lite instruction and data masters
go straight to the wrapper's ports. It is the minimal wrapper — the multi-core
arbitration and cache work lives in [`mips32_1x2`](../mips32_1x2/README.md) and
[`mips32_1x4`](../mips32_1x4/README.md). It was the CPU of the A-E4GX (EP4CGX75)
bring-up image (`iadtm_fpga/altera/cyclone_iv/a-e4gx75`) until 2026-12-24; that image
now runs two cores in `mips32_1x2`.

## Overview

- 1× `mips32_1` core (`CORE_ID = 0`, default parameters: FPU on, no CP2, no line port).
- No cache: the instruction and data masters connect straight to the ports.
- The `i_HRESP`/`d_HRESP` inputs are unused (the core takes no bus errors).
- `hw_irq`, `nmi`, `soft_reset`, `dint` and `eic_ss` are ports, passed straight to the core,
  and `eic_local`/`eic_ack` come back out (FEAT-051). `ll_invalidate` and the CP2 inputs are
  tied to 0. The A-E4GX image ties every interrupt input to 0.
- The EJTAG TAP ports `ej_tck`, `ej_tms`, `ej_tdi`, `ej_trst_n`, `ej_tdo`, `ej_tdo_oe`,
  `ej_prrst` and `ej_perrst` pass straight to the core (FEAT-086; with `EJTAG`, see the
  [`mips32_1` README](../mips32_1/README.md) §6.9). Tie `ej_trst_n` low with no probe, as the
  A-E4GX and ML505 tops do.
- Parameters `SHADOW_SETS` (1), `EIC_ENABLE` (0), `BIG_ENDIAN` (0), `EJTAG` (0), `MIPS16`
  (0), `SMALL_PAGES` (0), `TLB_ENTRIES` (16) and `FPU_ENABLE` (1) pass to the core; the defaults are the core's own. The
  [`mips32_1` README](../mips32_1/README.md) describes each option and port.
- Boots from `0xBFC0_0000` (physical `0x1FC0_0000`).

### Memory Map

The wrapper decodes nothing; the system around it supplies the map. The A-E4GX image
places a 16 KiB boot ROM at `0x1FC0_0000`, 128 KiB of program RAM, DDR2 at `0x0800_0000`
and `0x2000_0000`, and its host mailbox (see the
[A-E4GX README](../../../../iadtm_fpga/altera/cyclone_iv/a-e4gx75/README.md)).

## Design Gates

The staged build ladder below records how this wrapper is brought up, gate by
gate — the same framework used across the `iadtm_ip` CPU family. The per-core
ISA is inherited from the fully-verified [`mips32_1`](../mips32_1/README.md)
core; the gates here track *integration* work. Every passed gate stays listed
and is marked **Complete**.

### Staged Design Gates

- Gate 0 — complex top-level and external interface (AHB instruction/data masters; `hdl/mips32_1x1.sv`). **Complete.**
- Gate 1 — single-core aggregation (one `mips32_1` core, buses passed straight through). **Complete.**
- Gate 2 — per-core subsystems inherited from `mips32_1` (CP0 / CP1 / MMU; core-level UVM). **Complete.**
- Gate 3 — boot from `0xBFC0_0000` (physical `0x1FC0_0000`). **Complete** (structural).
- Gate 4 — verification baseline (reset, fetch, and four-cycle AHB wait-state smoke). **Complete** (`make verilator_all`, 2026-08-05). Since 2026-12-16 the bench builds every FEAT-051 option and checks that a rising `nmi` and a rising `soft_reset` each send fetch back to the reset vector.
- Gate 5 — synthesis + place-and-route closure. **Complete** on the EP4CGX75 (A-E4GX image, 25 MHz CPU clock).
- Gate 6 — FPGA bring-up. **Complete** on the A-E4GX (2026-11-27, CHANGELOG 2.08): the boot ROM's DDR2 test passes and host-loaded programs run.

### Completed Gates

- Gate 0 — complex top-level and external interface. **Complete.**
- Gate 1 — single-core aggregation. **Complete.**
- Gate 2 — inherited per-core CP0/CP1/MMU subsystems. **Complete.**
- Gate 3 — boot-ROM reset vector (structural). **Complete.**
- Gate 4 — wrapper-level Verilator integration smoke. **Complete.**
- Gate 5 — synthesis + P&R closure (EP4CGX75). **Complete.**
- Gate 6 — FPGA bring-up (A-E4GX). **Complete.**

### Roadmap Ladder

- None for the wrapper.

## Routed Layout on Nangate45

![mips32_1x1 routed on Nangate45: the whole die and a close-up](doc/mips32_1x1_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 619 x 619 µm |
| Cells, without fill and tap cells | 84,045 (7,813 sequential) |
| Cell area, without fill and tap cells | 146,220 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | -14.09 ns (**misses 10 ns**) |
| Worst hold slack | +0.030 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 10 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

Timing repair was cut short (only the worst path) to keep the run to about an hour, so a longer run
could do better.

As in [`mips32_1`](../mips32_1/README.md#94-routed-layout-on-nangate45), the FPU is not the limit:
leaving out the registers that feed it gives the same worst slack. That path runs from
`ex_pgpr_rd` to CP0's read data.

## Revision History

| Date | Change | Engineer |
|------|--------|----------|
| 2026-12-22 | Routed layout on Nangate45: picture, size and timing (misses 10 ns by 14.09 ns at the typical corner, with timing repair cut short). No RTL change. | Kyle D. Gilsdorf |
| 2026-12-19 | `SMALL_PAGES` (1 KB TLB pages, default 0) and `TLB_ENTRIES` (16 or 32, default 16) pass to the core. | Kyle D. Gilsdorf |
| 2026-12-17 | `FPU_ENABLE` passes to the core (default 1); the ML505 sets 0 to fit (BUG-090). | Kyle D. Gilsdorf |
| 2026-12-16 | FEAT-086: the EJTAG TAP ports `ej_*` brought out; the A-E4GX and ML505 tops and the bench tie `ej_trst_n` low. | Kyle D. Gilsdorf |
| 2026-12-16 | FEAT-051 options and ports brought out: parameters `SHADOW_SETS`, `EIC_ENABLE`, `BIG_ENDIAN`, `EJTAG`, `MIPS16`; ports `hw_irq`, `nmi`, `soft_reset`, `dint`, `eic_ss`, `eic_local`, `eic_ack` (were tied off inside). The A-E4GX top ties the new inputs to 0. Bench: all options on, NMI and soft reset restart fetch. | Kyle D. Gilsdorf |
| 2026-12-07 | Accuracy pass: no cache in the wrapper, interrupts tied off, the memory map belongs to the system, Gates 5 and 6 complete on the A-E4GX. | Kyle D. Gilsdorf |
| 2026-07-21 | Added unit README with the staged gate ladder. | Kyle D. Gilsdorf |
