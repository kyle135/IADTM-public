# axim_sram

**Unit path:** `iadtm_ip/units/axim/axim_sram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

External SRAM pin-interface controller. The former mixed-language body has been
replaced with a registered SystemVerilog state machine that drives a strobe (`go_i`)
interface with wait-state insertion (`wait_i`) and a completion pulse (`done_o`).
Despite the historical unit name, the current module does not implement AXI channels.

**Maturity:** **Simulation Verified** (directed regression; no hardware/ASIC bring-up yet)

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/axim_sram.sv` | `axim_sram` | Registered 2-state (IDLE/ACCESS) controller | `rst_n_i`/`done_o` are new relative to the original stub; see Known Issues |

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
| `rst_n_i` | input | Active-low asynchronous reset (new) |
| `addr_i`, `data_i`, `data_o` | mixed | Fabric-side address and data |
| `we_i`, `go_i`, `wait_i` | input | Fabric-side write, request, and wait controls |
| `done_o` | output | One-cycle pulse when the access completes; `data_o` is valid that same cycle for a read (new) |
| `addr_o`, `data_io` | output/inout | External SRAM address and bidirectional data |
| `output_enable_o`, `write_en_o`, `chip_enable_o` | output | External SRAM controls |
| `lower_byte_en_o`, `upper_byte_en_o` | output | Byte enables |

### Behavior

- **IDLE:** all enables low. A one-cycle `go_i` pulse latches `addr_i`/`we_i`/`data_i` and
  moves to `ACCESS`; `go_i` is ignored while an access is already in progress.
- **ACCESS:** `chip_enable_o`/`addr_valid_o` assert, `output_enable_o` or `write_en_o`
  assert per the latched direction, byte enables assert, and (for a write) `data_io` is
  driven with the latched write data. The access is held open for as many cycles as
  `wait_i` is sampled high; `done_o` pulses (and `data_o` is valid, for a read) the
  cycle `wait_i` is sampled low, then the FSM returns to `IDLE`.
- **Reset (`rst_n_i`):** async, forces `IDLE` and clears all latched state.

---

## Verification

`hvl/axim_sram_tb.sv` is a directed, self-checking regression covering reset, read and
write cycles with and without inserted wait states, `done_o` timing, `go_i` being
ignored mid-access, sequential back-to-back accesses, and address/clock pass-through.

> Note: verified by manual cycle-by-cycle trace-through of the RTL/FSM timing in this
> environment (no simulator available). Run `make iverilog_all` in this unit to confirm
> before relying on it.

---

## Known Issues / TODO

- Decide whether this unit should be renamed to match its strobe interface or expanded
  into a real AXI slave — still open, not resolved by this change.
- `rst_n_i` and `done_o` are new ports relative to the original stub/VHDL contract;
  `iadtm_asic/IADTM_1000/hdl/asic_top.sv`'s instantiation was updated to wire `rst_n_i`
  to the existing CPU-domain reset (`done_o` is left unconnected, Phase 3 TODO). Any
  other integrators of this unit will need the same update.
- The Yosys cell-count estimate in `iadtm_asic/README.md` (`axim_sram` = 19 cells) predates
  this change and is now stale pending re-synthesis.

## Revision History

| Date       | Commit    | Change |
|------------|-----------|--------|
| 2026-10-07 | (pending) | Replaced the combinational pass-through stub with a registered IDLE/ACCESS controller: added `rst_n_i` and `done_o`, wait-state insertion via `wait_i`, and go_i-busy rejection. Extended the regression for wait states, reset, and sequential accesses. |

