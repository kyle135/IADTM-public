# AHB

**Unit path:** `iadtm_ip/units/ahb`

## Overview

Top-level AHB-Lite (Advanced High-performance Bus Lite) library. Provides shared HDL and
HVL packages, an AHB SystemVerilog interface, and two sub-units: `ahb_arbiter` (the
full AHB arbiter, which has its own README) and `periph_top` (peripheral subsystem decoder).

---

## Directory Structure

```
ahb/
├── hdl/
│   └── ahb_hdl_pkg.sv           — Shared AHB-Lite type definitions and constants
├── hvl/
│   ├── ahb_hvl_pkg.sv           — Shared AHB UVM/HVL package
│   └── interface/src/
│       └── ahb_interface.sv     — AHB-Lite SystemVerilog clocking-block interface
├── ahb_arbiter/                 — AHB multi-master arbiter (has README)
└── periph_top/                  — Peripheral subsystem AHB slave decoder (has README)
```

---

## Shared Packages

| File | Purpose |
|------|---------|
| `hdl/ahb_hdl_pkg.sv` | AHB-Lite enumerations (`HTRANS`, `HBURST`, `HSIZE`, etc.), typedefs, and constants |
| `hvl/ahb_hvl_pkg.sv` | UVM agent/environment/sequence imports for AHB verification |
| `hvl/interface/src/ahb_interface.sv` | SystemVerilog interface with clocking blocks for AHB master and slave |

---

## Sub-Units

| Sub-unit | README | Description |
|----------|--------|-------------|
| `ahb_arbiter/` | Present | Full AHB multi-master arbiter |
| `periph_top/` | Present | Address decoder for GPIO, UART, Timer peripherals |

---

## Known Issues / TODO

- [ ] Verify `ahb_hdl_pkg.sv` includes all AHB4 signal types (HNONSEC, HEXCL for AHB5 extensions).
- [ ] Consider adding an AHB-to-APB bridge module to connect the AHB backbone to APB peripherals.
