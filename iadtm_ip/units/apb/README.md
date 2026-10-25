# APB

**Unit path:** `iadtm_ip/units/apb`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Top-level APB (Advanced Peripheral Bus) library. Provides shared HDL and HVL packages, the
`apb_decoder` that routes one master to N slaves, and the sub-units `apb_i2c`, `apb_memory`,
`apb_memory_interface`, `apb_ps2_controller`, `apb_sdram`, `apb_spi`, `apb_uart`, and `apb_vga`. Several of these wrappers (`apb_i2c`, `apb_spi`, `apb_uart`,
`apb_sdram`) put an APB register front-end on a shared protocol core from `units/peripheral/`, and
`apb_vga` reuses the `units/display/vga` core. Each sub-unit has its own `README.md`; see those for
per-unit detail.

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
├── apb_decoder/                — Parameterized one-master, N-slave APB address decoder
├── apb_i2c/                    — APB register-mapped I²C master (wraps peripheral/i2c)
├── apb_memory/                 — APB slave memory sub-unit
├── apb_memory_interface/       — APB memory interface sub-unit
├── apb_ps2_controller/         — APB PS/2 receiver sub-unit
├── apb_sdram/                  — APB wrapper for the peripheral/sdram controller
├── apb_spi/                    — APB SPI master (wraps peripheral/spi)
├── apb_uart/                   — APB UART (wraps peripheral/uart)
└── apb_vga/                    — APB memory-mapped VGA (reuses display/vga)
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
| `apb_decoder` | Functional; self-checking TB (seven configurations) |
| `apb_i2c` sub-unit | RTL complete; no TB yet (`NO_HVL.md`) |
| `apb_memory` sub-unit | Functional; full UVM environment |
| `apb_memory_interface` sub-unit | Functional; UVM TB |
| `apb_ps2_controller` sub-unit | Functional; directed + UVM TBs |
| `apb_sdram` sub-unit | RTL complete; placeholder Makefile, no TB yet |
| `apb_spi` sub-unit | Functional; directed TB |
| `apb_uart` sub-unit | Functional; directed + UVM TBs |
| `apb_vga` sub-unit | Functional; directed smoke TB |

---

## Known Issues / TODO

- The boards' `apb_peripherals.sv` and `apb_io_decoder` still decode by hand; they could use `apb_decoder`.
