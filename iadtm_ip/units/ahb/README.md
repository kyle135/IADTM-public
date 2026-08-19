# AHB

**Unit path:** `iadtm_ip/units/ahb`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Top-level AHB-Lite (Advanced High-performance Bus Lite) library. Provides shared HDL and
HVL packages, an AHB SystemVerilog interface, and four sub-units: `ahb_arbiter` (the full
AHB multi-master arbiter), `ahb_direct_mapped_cache` (a direct-mapped cache controller),
`ahb_to_axim` (an AHB-Lite → AXI4-Lite bridge), and `periph_top` (the peripheral subsystem
decoder). Each sub-unit has its own README.

---

## Directory Structure

```
ahb/
├── Makefile                     — Shared-source inspection entry point
├── inc/ahb_filelist.mk          — Shared HDL/HVL source manifest
├── hdl/
│   └── ahb_hdl_pkg.sv           — Shared AHB-Lite type definitions and constants
├── hvl/
│   ├── ahb_hvl_pkg.sv           — Shared AHB UVM/HVL package
│   └── interface/src/
│       └── ahb_interface.sv     — AHB-Lite SystemVerilog clocking-block interface
├── ahb_arbiter/                 — AHB multi-master arbiter (has README)
├── ahb_direct_mapped_cache/     — AHB-Lite wrapper around a direct-mapped write-back cache (RTL + smoke TB; hit/miss/dirty-line coverage)
├── ahb_to_axim/                 — AHB-Lite slave to AXI4-Lite master bridge (has README + TB)
└── periph_top/                  — Peripheral subsystem AHB slave decoder (has README)
```

---

## Shared Packages

| File | Purpose |
|------|---------|
| `hdl/ahb_hdl_pkg.sv` | AHB-Lite enumerations (`HTRANS`, `HBURST`, `HSIZE`, etc.), typedefs, and constants |
| `hvl/ahb_hvl_pkg.sv` | UVM agent/environment/sequence imports for AHB verification |
| `hvl/interface/src/ahb_interface.sv` | SystemVerilog interface with clocking blocks for AHB master and slave |

Verify the shared source manifest without invoking a simulator:

```bash
make -C iadtm_ip/units/ahb check-sources
```

---

## Sub-Units

| Sub-unit | README | Description |
|----------|--------|-------------|
| `ahb_arbiter/` | Present | Full AHB multi-master arbiter |
| `ahb_direct_mapped_cache/` | Present | AHB-Lite wrapper around a direct-mapped write-back cache; smoke TB now covers hit/miss/dirty-line, delayed-memory timing, protocol checks, reset recovery, and follow-on transaction behavior |
| `ahb_to_axim/` | Present | AHB-Lite slave to AXI4-Lite master 1-to-1 protocol bridge (directed TB) |
| `periph_top/` | Present | Address decoder for GPIO, UART, Timer peripherals |

---

## Known Issues / TODO

- Add a standalone package/interface lint target when a simulator with UVM support is
  available in CI. Functional regressions remain owned by the child units.
