# fifo_read_buffer

**Unit path:** `iadtm_ip/units/fifo/fifo_read_buffer`

## Overview

Two-entry elastic buffer that absorbs the one-cycle read latency of an external
synchronous FIFO and presents data on a first-word fall-through (FWFT / look-ahead)
interface. The consumer pops via `(rd_en, rd_data, rd_empty)` with no latency bubble
after the first word is available.

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `DW` | 32 | Data width in bits |
| `DEPTH` | 2 | Internal staging depth (1 or 2) |

## Port Map

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk` | in | 1 | Clock |
| `rstn` | in | 1 | Active-low reset |
| `fifo_rena` | out | 1 | FIFO read-enable (fetch request) |
| `fifo_rdata` | in | DW | Raw FIFO read data (valid one cycle after `fifo_rena`) |
| `fifo_empty` | in | 1 | Upstream FIFO empty flag |
| `rd_en` | in | 1 | Consumer read enable |
| `rd_data` | out | DW | Data output (valid when `!rd_empty`) |
| `rd_empty` | out | 1 | Buffer empty — no data available |

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/fifo_read_buffer.sv` | `fifo_read_buffer` | ✅ Complete |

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
