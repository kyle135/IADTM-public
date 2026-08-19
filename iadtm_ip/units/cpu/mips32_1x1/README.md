# mips32_1x1 — Single-Core MIPS32 CPU Complex

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

`mips32_1x1` is the single-core member of the MIPS32 complex family: one
[`mips32_1`](../mips32_1/README.md) core wrapped with AHB-Lite instruction and
data masters onto the system bus, resource-optimized for the Altera Cyclone IV
GX EP4CGX150. It is the minimal aggregation wrapper — the multi-core arbitration
and cache work lives in [`mips32_1x2`](../mips32_1x2/README.md) and
[`mips32_1x4`](../mips32_1x4/README.md).

## Overview

- 1× `mips32_1` core with AHB-Lite instruction and data ports.
- Minimal I-cache (passthrough AHB bridge).
- Direct AHB instruction and data masters to the system bus.
- Boot from `0x1FC0_0000` (shared boot ROM).

### Memory Map

| Range | Size | Region |
|-------|------|--------|
| `0x0000_0000 .. 0x0FFF_FFFF` | 256 MB | SDRAM (cacheable) |
| `0x1000_0000 .. 0x1000_00FF` | 256 B  | Peripherals (system APB) |
| `0x1FC0_0000 .. 0x1FCF_FFFF` | 64 KB  | Boot ROM |
| `0x1FFE_0000 .. 0x1FFE_000F` | 16 B   | CPU control regs (unused in single-core) |

## Design Gates

The staged build ladder below records how this wrapper is brought up, gate by
gate — the same framework used across the `iadtm_ip` CPU family. The per-core
ISA is inherited from the fully-verified [`mips32_1`](../mips32_1/README.md)
core; the gates here track *integration* work. Every passed gate stays listed
and is marked **Complete**.

### Staged Design Gates

- Gate 0 — complex top-level and external interface (AHB instruction/data masters; `hdl/mips32_1x1.sv`). **Complete.**
- Gate 1 — single-core aggregation (one `mips32_1` core with the passthrough I-cache AHB bridge). **Complete.**
- Gate 2 — per-core subsystems inherited from `mips32_1` (CP0 / CP1 / MMU; core-level UVM). **Complete.**
- Gate 3 — boot from `0x1FC0_0000` against the shared boot ROM. **Complete** (structural).
- Gate 4 — verification baseline (reset, fetch, and four-cycle AHB wait-state smoke). **Complete** (`make verilator_all`, 2026-08-05).
- Gate 5 — synthesis + place-and-route closure on EP4CGX150. **Pending**.
- Gate 6 — FPGA bring-up on EP4CGX150. **Pending**.

### Completed Gates

- Gate 0 — complex top-level and external interface. **Complete.**
- Gate 1 — single-core aggregation. **Complete.**
- Gate 2 — inherited per-core CP0/CP1/MMU subsystems. **Complete.**
- Gate 3 — boot-ROM reset vector (structural). **Complete.**
- Gate 4 — wrapper-level Verilator integration smoke. **Complete.**

### Roadmap Ladder

- Gate 5 — synthesis + P&R closure.
- Gate 6 — EP4CGX150 FPGA bring-up.

## Revision History

| Date | Change | Engineer |
|------|--------|----------|
| 2026-07-21 | Added unit README with the staged gate ladder. | Kyle D. Gilsdorf |
