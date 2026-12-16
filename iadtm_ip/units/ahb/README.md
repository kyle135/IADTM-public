# AHB

**Unit path:** `iadtm_ip/units/ahb`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Top-level AHB-Lite (Advanced High-performance Bus Lite) library. Provides shared HDL and
HVL packages, an AHB SystemVerilog interface, and six sub-units: `ahb_arbiter` (the full
AHB multi-master arbiter), `ahb_decoder` (an N-slave decoder with a default slave),
`ahb_direct_mapped_cache` (a direct-mapped cache controller), `ahb_to_apb` (an AHB-Lite →
APB4 bridge), `ahb_to_axim` (an AHB-Lite → AXI4-Lite bridge), and `periph_top` (the
peripheral subsystem decoder). Each sub-unit has its own README.

---

## Directory Structure

```
ahb/
├── Makefile                     — Shared-source checks and the Verilator lint target
├── inc/ahb_filelist.mk          — Shared HDL/HVL source manifest
├── hdl/
│   └── ahb_hdl_pkg.sv           — Shared AHB-Lite type definitions and constants
├── hvl/
│   ├── ahb_hvl_pkg.sv           — Shared AHB UVM/HVL package
│   ├── ahb_lint_top.sv          — Lint/elaboration top (not in the filelist)
│   └── interface/src/
│       └── ahb_interface.sv     — AHB-Lite SystemVerilog clocking-block interface
├── ahb_arbiter/                 — AHB multi-master arbiter (has README)
├── ahb_decoder/                 — Parameterized N-slave AHB-Lite decoder with a default slave (has README + TB)
├── ahb_direct_mapped_cache/     — AHB-Lite wrapper around a direct-mapped write-back cache (RTL + smoke TB; hit/miss/dirty-line coverage)
├── ahb_to_apb/                  — AHB-Lite slave to APB4 master bridge (has README + TB)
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

Lint and elaborate the packages and interface on their own, against UVM:

```bash
make -C iadtm_ip/units/ahb verilator_lint
```

This runs Verilator (`VERILATOR_HOME`, 5.052 by default) with `--lint-only --Wall` over
`uvm_pkg.sv` from `UVM_SRC`, the shared sources, and `hvl/ahb_lint_top.sv`, and writes
`ahb_lint_top_verilator_lint.log`. Any warning fails the target; only `TIMESCALEMOD` is
off, because no package in the repository carries a `` `timescale``. The top imports both
packages, assigns the `ahb_hdl_pkg` encodings to the interface signals, which catches a width
mismatch between the two, instantiates `ahb_interface` at its default widths and with
`D = 64`, takes `master` and `slave` modport handles, and passes `virtual ahb_interface`
through `uvm_config_db`. It takes about 3 s. Verilator 5.052 rejects a modport virtual
interface as a `uvm_config_db` type parameter, so only the full interface goes through it.

---

## Sub-Units

| Sub-unit | README | Description |
|----------|--------|-------------|
| `ahb_arbiter/` | Present | Full AHB multi-master arbiter |
| `ahb_decoder/` | Present | Parameterized one-master, N-slave AHB-Lite decoder: base/mask windows, data-phase response mux, default slave with the two-cycle ERROR (self-checking TB, six configurations) |
| `ahb_to_apb/` | Present | AHB-Lite slave to APB4 master bridge: waits for `HREADY`, returns `PSLVERR` as ERROR, drives `PSTRB`/`PPROT` (self-checking TB) |
| `ahb_direct_mapped_cache/` | Present | AHB-Lite wrapper around a direct-mapped write-back cache; smoke TB now covers hit/miss/dirty-line, delayed-memory timing, protocol checks, reset recovery, and follow-on transaction behavior |
| `ahb_to_axim/` | Present | AHB-Lite slave to AXI4-Lite master 1-to-1 protocol bridge (directed TB) |
| `periph_top/` | Present | Address decoder for GPIO, UART, Timer peripherals |

---

## Known Issues / TODO

No unit-specific open item is recorded. Functional regressions remain owned by the child
units. CI does not run `verilator_lint`: the sanity workflow installs Ubuntu's Verilator
package, and `UVM_SRC` in `tools.mk` defaults to an absolute NAS path.
