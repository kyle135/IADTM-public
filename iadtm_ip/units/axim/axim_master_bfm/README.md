# axim_master_bfm

**Unit path:** `iadtm_ip/units/axim/axim_master_bfm`

## Overview

AXI4-Lite Master Bus Functional Model (BFM). Provides a SystemVerilog interface with
clocking blocks and task-based methods for driving AXI4-Lite transactions in testbenches.
This is a verification component, not synthesisable RTL.

---

## HVL Files

| File | Type | Status |
|------|------|--------|
| `hvl/axim_master_bfm.sv` | SystemVerilog interface | **Present** |

---

## Interface: `axi4_lite_memory_mapped_if`

An interface with localparams defining the standard AXI4-Lite bus widths:

| Localparam | Value | Description |
|------------|-------|-------------|
| `AXI` | 1 | User ID width |
| `AXA` | 32 | Address width |
| `AXL` | 8 | Burst length width |
| `AXS` | 3 | Burst size width |
| `AXT` | 2 | Burst type width |
| `AXP` | 3 | Protection flags width |
| `AXC` | 3 | Cache flags width |
| `AXD` | — | Data width (set at instantiation) |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |

Ports: `axim_clk`, `axim_rst` (inputs via interface declaration).

---

## Design State

| Layer | Status |
|-------|--------|
| Interface definition | Present |
| Task-based BFM methods (read/write) | Audit needed |
| Testbench integration | Used by axim sub-unit testbenches |

---

## Known Issues / TODO

- [ ] Audit interface for completeness of all AXI4-Lite channel signals (AW, W, B, AR, R).
- [ ] Verify task `axim_write()` and `axim_read()` (or equivalent) are implemented with proper handshaking.
- [ ] Add documentation comments to each task/method explaining its usage.
