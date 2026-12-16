# APB

**Unit path:** `iadtm_ip/units/apb`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Top-level APB (Advanced Peripheral Bus) library. It holds the shared HDL and HVL
packages, the `ahb_to_apb_bridge` (`hdl/`), and these sub-units:

| Sub-unit | What it is |
|---|---|
| `apb_decoder` | Parameterized one-master, N-slave decoder (base/mask windows, SLVERR when unmapped) |
| `apb_register_bank` | Generic APB4 register bank: ID, capabilities, interrupt block and N general registers with per-bit software/hardware ownership |
| `apb_io_decoder` | Fixed three-slave decoder for the Basys 2 seven-segment, PS/2 and VGA slaves |
| `apb_bist_sequencer` | Free-running APB master running a UART/I2C self-test (unused) |
| `apb_i2c`, `apb_spi`, `apb_uart`, `apb_sdram` | Register front ends on the shared cores in `units/peripheral/` |
| `apb_sdcard` | SD-card host (4-bit SD bus) with its own `sd_sdio_core` |
| `apb_ps2_controller` | PS/2 receiver |
| `apb_seven_segment` | Register wrapper on `display/seven_segment` |
| `apb_vga` | Register and framebuffer-write wrapper on `display/vga` |
| `apb_memory`, `apb_memory_interface` | APB memory slave, and a slave front end for an external memory port |

Each sub-unit has its own `README.md`.

### `ahb_to_apb_bridge`

AHB-Lite slave to APB3 master: an AHB transfer is held with `HREADY` low while the
bridge runs one APB setup and access phase and waits for `PREADY`. Limits, all by design
at present: `PSLVERR` is not forwarded (`HRESP` is always OKAY); there is no `PSTRB`
(APB3), so a byte or halfword store writes the whole APB word; `HSIZE` is ignored; and
there is no `HREADYIN` input, so on a multi-slave AHB bus the bridge must not see `HSEL`
while another slave is still stalling the bus. In `mips32_1x1` on the ML505 it is the only
slave on the peripheral bus.

---

## Directory Structure

```
apb/
├── hdl/
│   ├── ahb_to_apb_bridge.sv    — AHB-Lite to APB3 bridge
│   └── apb_hdl_pkg.sv          — Shared APB type definitions and constants
├── hvl/
│   ├── apb_hvl_pkg.sv          — Shared APB HVL package
│   ├── interface/src/apb_interface.sv — APB interface with master tasks
│   └── agent/ config/ driver/ environment/ monitor/ sequence/ sequence_items/ sequencer/
├── doc/                        — AMBA APB specification (IHI0024E)
├── inc/apb_filelist.mk
├── apb_bist_sequencer/  apb_decoder/  apb_i2c/  apb_io_decoder/  apb_memory/
├── apb_memory_interface/  apb_ps2_controller/  apb_register_bank/  apb_sdcard/  apb_sdram/
├── apb_seven_segment/  apb_spi/  apb_uart/  apb_vga/
└── README.md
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

| Unit | Bench |
|-------|--------|
| `apb_decoder` | Self-checking, seven configurations |
| `apb_register_bank` | Self-checking against a reference model, three configurations |
| `apb_i2c` | Register checks plus WRITE/READ against an `i2c_slave` model, including NACKs |
| `apb_memory` | Directed (`apb_memory_tb`); the UVM files are not built |
| `apb_memory_interface` | UVM |
| `apb_ps2_controller` | Directed and UVM |
| `apb_sdcard` | Against an in-bench SD-card model (CRC7/CRC16); passes in Verilator and xsim |
| `apb_sdram` | WRITE/READ against a model, plus an `SD_ASYNC = 1` instance |
| `apb_spi` | Registers plus single-lane and quad reads of `spi_nor_model` (48 checks) |
| `apb_uart` | Directed (18 checks) and UVM |
| `apb_vga` | Directed (14 checks) |
| `apb_bist_sequencer` | Against a behavioural UART and I2C responder, runs R1-R4 |
| `apb_io_decoder` | Window decode, unmapped accesses, response mux, forwarding |
| `apb_seven_segment` | Registers, digit slots, PSLVERR, deselected writes |
| `ahb_to_apb_bridge` | None of its own; exercised inside `mips32_1x1` on the ML505 |

---

## Known Issues / TODO

- The boards' `apb_peripherals.sv` and `apb_io_decoder` still decode by hand; they could use `apb_decoder`.
