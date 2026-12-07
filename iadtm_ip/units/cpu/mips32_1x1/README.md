# mips32_1x1 — Single-Core MIPS32 CPU Complex

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

`mips32_1x1` is the single-core member of the MIPS32 complex family: one
[`mips32_1`](../mips32_1/README.md) core whose AHB-Lite instruction and data masters
go straight to the wrapper's ports. It is the minimal wrapper — the multi-core
arbitration and cache work lives in [`mips32_1x2`](../mips32_1x2/README.md) and
[`mips32_1x4`](../mips32_1x4/README.md). It is the CPU of the A-E4GX (EP4CGX75)
bring-up image (`iadtm_fpga/altera/cyclone_iv/a-e4gx75`).

## Overview

- 1× `mips32_1` core (`CORE_ID = 0`, default parameters: FPU on, no CP2, no line port).
- No cache: the instruction and data masters connect straight to the ports.
- The `i_HRESP`/`d_HRESP` inputs are unused (the core takes no bus errors).
- `hw_irq`, `ll_invalidate` and the CP2 inputs are tied to 0, so the core takes no
  hardware interrupts.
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
- Gate 4 — verification baseline (reset, fetch, and four-cycle AHB wait-state smoke). **Complete** (`make verilator_all`, 2026-08-05).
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

- None for the wrapper. Hardware interrupts would need `hw_irq` brought out to a port.

## Revision History

| Date | Change | Engineer |
|------|--------|----------|
| 2026-12-07 | Accuracy pass: no cache in the wrapper, interrupts tied off, the memory map belongs to the system, Gates 5 and 6 complete on the A-E4GX. | Kyle D. Gilsdorf |
| 2026-07-21 | Added unit README with the staged gate ladder. | Kyle D. Gilsdorf |
