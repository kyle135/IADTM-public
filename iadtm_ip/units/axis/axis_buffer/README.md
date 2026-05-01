# axis_buffer

**Unit path:** `iadtm_ip/units/axis/axis_buffer`

## Overview

A single-entry AXI-Stream buffer (1-deep register slice) that provides a registered
ready/valid handshake stage between an AXI-Stream source and sink. Useful for timing
closure and pipeline staging.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_buffer.sv` | `axis_buffer` | **Present** (completeness uncertain) |

---

## Module: `axis_buffer`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width in bits |

| Port | Direction | Description |
|------|-----------|-------------|
| `axis_clk` | input | AXI-Stream clock |
| `axis_rstn` | input | AXI-Stream reset (active-low) |
| `axis_in_ready` | output | Ready to accept data from upstream |
| `axis_in_valid` | input | Upstream data valid |
| `axis_in_data[D-1:0]` | input | Upstream data |
| `axis_out_ready` | input | Downstream ready |
| `axis_out_valid` | output | Downstream data valid |
| `axis_out_data[D-1:0]` | output | Downstream data |

---

## Verification

No testbench found in the directory.

---

## Known Issues / TODO

- [ ] Audit module body for completeness — verify the registered skid buffer handles all backpressure scenarios correctly.
- [ ] Write testbench: verify full-throughput path, backpressure from sink (ready de-asserted), bubble insertion, reset behaviour.
