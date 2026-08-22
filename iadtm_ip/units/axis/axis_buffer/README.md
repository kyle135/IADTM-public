# axis_buffer

**Unit path:** `iadtm_ip/units/axis/axis_buffer`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

A single-entry AXI-Stream buffer (1-deep register slice) that provides a registered
ready/valid handshake stage between an AXI-Stream source and sink. Useful for timing
closure and pipeline staging.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_buffer.sv` | `axis_buffer` | **Implemented** |

---

## Module: `axis_buffer`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width in bits |

| Port | Direction | Description |
|------|-----------|-------------|
| `axis_clk` | input | AXI-Stream clock |
| `axis_rst_n` | input | AXI-Stream reset (active-low) |
| `axis_in_ready` | output | Ready to accept data from upstream |
| `axis_in_valid` | input | Upstream data valid |
| `axis_in_data[D-1:0]` | input | Upstream data |
| `axis_out_ready` | input | Downstream ready |
| `axis_out_valid` | output | Downstream data valid |
| `axis_out_data[D-1:0]` | output | Downstream data |

---

## Verification

`hvl/axis_buffer_tb.sv` is a directed, self-checking regression covering a single beat,
continuous traffic, alternating stalls, downstream backpressure, and reset behavior.

---

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
