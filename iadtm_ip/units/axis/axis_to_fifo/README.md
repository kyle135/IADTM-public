# axis_to_fifo

**Unit path:** `iadtm_ip/units/axis/axis_to_fifo`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI-Stream to FIFO interface adapter. Accepts AXI-Stream input (`tvalid`/`tready`/`tdata`) and drives the corresponding FIFO write-side signals. Uses an internal `axis_buffer` for pipeline buffering and handles back-pressure from the FIFO `fifo_full` flag.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_to_fifo.sv` | `axis_to_fifo` | **Complete** |

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXD`     | 64      | Data bus width in bits |

---

## Port Map

| Port          | Direction | Width       | Description |
|---------------|-----------|-------------|-------------|
| `axis_clk`    | input     | 1           | Clock |
| `axis_rst_n`   | input     | 1           | Active-low reset |
| `axis_tready` | output    | 1           | AXI-Stream ready (deasserted when `fifo_full`) |
| `axis_tvalid` | input     | 1           | AXI-Stream data valid |
| `axis_tdata`  | input     | `[AXD-1:0]` | AXI-Stream data |
| `fifo_wdata`  | output    | `[AXD-1:0]` | FIFO write data |
| `fifo_wena`   | output    | 1           | FIFO write enable |
| `fifo_full`   | input     | 1           | FIFO full flag (causes back-pressure) |

---

## Architecture

All handshaking is delegated to an internal `axis_buffer` instance. The FIFO write-enable is gated by `~fifo_full` after the buffer has committed a valid word.

```mermaid
flowchart LR
    Src["AXI-Stream\nSource"] -- "tvalid / tdata" --> BUF["axis_buffer"]
    BUF -- "tready\n(axis_tready)" --> Src
    BUF -- "out_valid" --> WE{"`~fifo_full`"}
    BUF -- "out_data\n(fifo_wdata)" --> FIFO["Downstream\nFIFO"]
    WE -- "fifo_wena" --> FIFO
    FIFO -- "fifo_full" --> WE
    WE -- "out_ready" --> BUF
```

### Write Enable Logic

```
fifo_wena  = axis_out_valid && ~fifo_full
fifo_wdata = axis_out_data
```

Back-pressure flows: `fifo_full` → `axis_buffer.axis_out_ready` → `axis_buffer.axis_in_ready` → `axis_tready`.

---

## Verification

| File | Status | Description |
|------|--------|-------------|
| `hvl/axis_to_fifo_tb.sv` | **Complete** | Directed self-checking testbench |

### Test Cases

| Test | Description |
|------|-------------|
| **T1** | Single beat — send one word, verify `fifo_wena` pulses and `fifo_wdata` correct |
| **T2** | Burst of 8 beats — verify all 8 values written to FIFO in order |
| **T3** | Back-pressure: assert `fifo_full`, verify `axis_tready` deasserts |
| **T4** | Single beat after `fifo_full` clears — normal flow resumes |

---

## Known Issues / TODO

- No `tlast` / `tkeep` / `tid` support — single-beat data words only.
