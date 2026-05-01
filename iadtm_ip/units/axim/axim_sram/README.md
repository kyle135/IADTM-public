# axim_sram

**Unit path:** `iadtm_ip/units/axim/axim_sram`

## Overview

AXI4 to SRAM memory interface. The HDL file `sram_memory_interface.sv` bridges an AXI4
master to an external SRAM device. The file contains mixed VHDL/SystemVerilog syntax
(a `library IEEE; use IEEE.STD_LOGIC_1164.ALL;` preamble in a `.sv` file), indicating
it requires cleanup.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/sram_memory_interface.sv` | `sram_memory_interface` | **Buggy** | VHDL library imports in a SystemVerilog file; may not compile |

---

## Module: `sram_memory_interface`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `ADDR_WIDTH` | 26 | SRAM address bus width |
| `DATA_WIDTH` | 16 | SRAM data bus width (16-bit SRAM typical) |

### Ports (partial)

| Port | Direction | Description |
|------|-----------|-------------|
| `clk_o` | output | Clock output to SRAM |
| AXI4 slave channels | — | AW, W, B, AR, R |
| `sram_addr[ADDR_WIDTH-1:0]` | output | SRAM address |
| `sram_data[DATA_WIDTH-1:0]` | inout | SRAM data bus (bidirectional) |
| `sram_oen` | output | Output enable (active-low) |
| `sram_wen` | output | Write enable (active-low) |
| `sram_cen` | output | Chip enable (active-low) |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`sram_memory_interface.sv`**: Remove `library IEEE; use IEEE.STD_LOGIC_1164.ALL;` lines — these are VHDL and are invalid in a SystemVerilog file.
- [ ] Audit full module body for completeness after syntax cleanup.
- [ ] Write testbench with an SRAM model: verify write/read round-trips, bus-turnaround cycles for reads, and burst support.
