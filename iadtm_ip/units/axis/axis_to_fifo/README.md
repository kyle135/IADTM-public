# axis_to_fifo

**Unit path:** `iadtm_ip/units/axis/axis_to_fifo`

## Overview

AXI-Stream to FIFO interface adapter. Accepts AXI-Stream input (`valid`/`ready`/`data`)
and drives the corresponding FIFO write-side signals. Handles flow control between the
streaming protocol and FIFO push interface.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_to_fifo.sv` | `axis_to_fifo` | **Present** (completeness uncertain) |

---

## Module: `axis_to_fifo`

| Port group | Description |
|-----------|-------------|
| `axis_clk`, `axis_rstn` | Clock and active-low reset |
| AXI-Stream slave (`s_axis_*`) | `tvalid`, `tready`, `tdata`, `tlast` |
| FIFO push interface | `fifo_wr_en`, `fifo_wr_data`, `fifo_full` |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Audit module body for completeness.
- [ ] Write testbench: verify streaming data is correctly written to FIFO, backpressure (`fifo_full`) de-asserts `s_axis_tready`, `tlast` handling.
