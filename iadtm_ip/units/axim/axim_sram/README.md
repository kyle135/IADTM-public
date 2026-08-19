# axim_sram

**Unit path:** `iadtm_ip/units/axim/axim_sram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

External SRAM pin-interface prototype. The former mixed-language body has been
replaced with valid SystemVerilog that drives safe controls and passes a
single-cycle strobe interface through to the SRAM pins. Despite the historical
unit name, the current module does not implement AXI channels.

**Maturity:** **Behavioral**

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/axim_sram.sv` | `axim_sram` | Behavioral safe-output/pass-through implementation | Controller state machine remains TODO |

---

## Module: `axim_sram`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `ADDR_WIDTH` | 26 | SRAM address bus width |
| `DATA_WIDTH` | 16 | SRAM data bus width (16-bit SRAM typical) |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `clk_o` | output | Clock output to SRAM |
| `addr_i`, `data_i`, `data_o` | mixed | Fabric-side address and data |
| `we_i`, `go_i`, `wait_i` | input | Fabric-side write, request, and wait controls |
| `addr_o`, `data_io` | output/inout | External SRAM address and bidirectional data |
| `output_enable_o`, `write_en_o`, `chip_enable_o` | output | External SRAM controls |
| `lower_byte_en_o`, `upper_byte_en_o` | output | Byte enables |

---

## Verification

`hvl/axim_sram_tb.sv` is a directed, self-checking regression for the current
pass-through contract. It covers idle controls, read and write pin direction,
address/clock propagation, and a simple external SRAM data model.

---

## Known Issues / TODO

- Decide whether this unit should be renamed to match its strobe interface or expanded into a real AXI slave.
- Implement wait-state handling and a registered read/write state machine.
- Extend the SRAM-model regression for wait states, bus-turnaround cycles, and the
  final registered controller contract.
