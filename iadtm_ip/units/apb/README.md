# APB

**Unit path:** `iadtm_ip/units/apb`

## Overview

Top-level APB (Advanced Peripheral Bus) library. Provides shared HDL and HVL packages plus
three sub-units: `apb_memory`, `apb_memory_interface`, and `apb_ps2_controller`. Sub-units have `README.md`
files; see those for per-unit detail.

---

## Directory Structure

```
apb/
├── hdl/
│   └── apb_hdl_pkg.sv          — Shared APB type definitions and constants
├── hvl/
│   ├── apb_hvl_pkg.sv          — Shared APB UVM/HVL package
│   └── interface/src/
│       └── apb_interface.sv    — APB SystemVerilog interface
├── apb_memory/                 — APB slave memory sub-unit (has README)
└── apb_memory_interface/       — APB memory interface sub-unit (has README)
└── apb_ps2_controller/         — APB PS/2 controller sub-unit (has README)
```

---

## Shared Packages

| File | Purpose |
|------|---------|
| `hdl/apb_hdl_pkg.sv` | APB bus signal typedefs, parameter constants |
| `hvl/apb_hvl_pkg.sv` | UVM agent/env/seq imports for APB verification |
| `hvl/interface/src/apb_interface.sv` | SystemVerilog clocking-block interface for APB |

---

## Design State

| Layer | Status |
|-------|--------|
| Shared HDL package | Present |
| Shared HVL package | Present |
| APB interface | Present |
| `apb_memory` sub-unit | See sub-unit README |
| `apb_memory_interface` sub-unit | See sub-unit README |
| `apb_ps2_controller` sub-unit | See sub-unit README |

---

## Known Issues / TODO

- [ ] Verify `apb_hdl_pkg.sv` covers all standard APB4 signal types (PPROT, PSTRB, PSLVERR).
- [ ] Consider adding a top-level APB decoder/crossbar module to route to multiple slaves.
