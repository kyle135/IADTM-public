# Shift Register

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/shift_register`

## Overview

This unit is intended to implement a parameterised left shift register. The single HDL file is
incomplete — the port list is truncated and there is no module body.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/shift_register.sv` | `LeftShiftRegister` | **Incomplete** | Port list cuts off mid-declaration (`input bit` with no signal name); no module body |

---

## Intended Design

A left shift register with the following expected interface (inferred from module name and partial port list):

| Parameter | Description |
|-----------|-------------|
| `N` (or `WIDTH`) | Register width in bits |

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | Clock |
| `rst[n]` | input | Reset |
| `shift_en` | input | Shift enable |
| `serial_in` | input | Serial data input (LSB or MSB) |
| `parallel_out` | output `[N-1:0]` | Parallel output |
| `serial_out` | output | Serial output from the other end |

---

## Verification

No testbench exists. Module must be completed before verification can proceed.

---

## Known Issues / TODO

- [ ] **`shift_register.sv`**: Complete the port list (add signal name after `input bit`) and implement the shift register body.
- [ ] Decide on shift direction (module name implies left), reset polarity, and whether synchronous or asynchronous reset is appropriate.
- [ ] Write a directed testbench covering: load, shift-left, serial output, edge cases at boundaries.
