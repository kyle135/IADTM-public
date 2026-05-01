# System Controller Unit (SCU)

**Unit path:** `iadtm_ip/units/system_controller_unit`

## Overview

Top-level system controller that generates derived clocks (100 MHz, 50 MHz) and
synchronised reset signals from an input reference clock. Acts as the root of the
clock and reset distribution tree for the SoC.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/system_controller_unit.sv` | `scu` | **Buggy** | Uses `input`/`output` port statements without a proper port list parentheses in module declaration |

---

## Module: `scu`

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | Input reference clock |
| `rstn` | input | Input active-low reset |
| `clk_100MHz` | output | 100 MHz derived clock |
| `clk_50MHz` | output | 50 MHz derived clock |
| `async_rst_100MHz` | output | Asynchronous reset for 100 MHz domain |
| `async_rst_50MHz` | output | Asynchronous reset for 50 MHz domain |

---

## Sub-Units

| Sub-unit | README | Status |
|----------|--------|--------|
| `clock_generator/` | See sub-unit README | Present but buggy |
| `performance_counter/` | See sub-unit README | Present |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`system_controller_unit.sv`**: Fix module declaration — `module scu;` must be `module scu (...)` with proper port list.
- [ ] The SCU likely needs to instantiate a PLL or clock-divider primitive for FPGA targets — platform-specific IP needed.
- [ ] Write testbench: verify reset de-assertion sequence, clock frequency ratios.
