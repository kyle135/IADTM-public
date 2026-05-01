# FIFOReadBuffer

**Unit path:** `iadtm_ip/units/fifo/FIFOReadBuffer`

## Overview

FIFO read buffer unit. The `hdl/` directory exists but contains no HDL source files —
this is an empty placeholder. The exact intended behaviour is not documented.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/` | — | **No HDL files found** |

---

## Intended Design

Likely a read-side buffer or output register for a FIFO: captures data on a read-enable
pulse and holds it stable until the next read. Expected interface:

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | Clock |
| `rstn` | input | Reset |
| `fifo_rd_en` | input | FIFO read enable |
| `fifo_rd_data[D-1:0]` | input | Raw FIFO read data |
| `buf_valid` | output | Buffered data valid |
| `buf_data[D-1:0]` | output | Buffered data |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Create and implement `hdl/fifo_read_buffer.sv` (or clarify intended file name).
- [ ] Write testbench after HDL is implemented.
