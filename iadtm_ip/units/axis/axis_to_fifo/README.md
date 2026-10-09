# axis_to_fifo

**Unit path:** `iadtm_ip/units/axis/axis_to_fifo`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI-Stream to FIFO interface adapter. Accepts AXI-Stream input (`tvalid`/`tready`/`tdata`) and drives the corresponding FIFO write-side signals. A one-entry holding register decouples the stream from the FIFO so that a word is never dropped when the FIFO fills, and the optional `TLAST`, `TKEEP`, and `TID` sidebands can be carried alongside the data to the FIFO write port.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_to_fifo.sv` | `axis_to_fifo` | **Complete** |

---

## Parameters

| Parameter   | Default | Description |
|-------------|---------|-------------|
| `AXD`       | 64      | Data bus width in bits (a multiple of 8; `TKEEP` is `AXD/8` bits wide) |
| `USE_TLAST` | 0       | 1 = carry `axis_tlast` to `fifo_wlast` |
| `USE_TKEEP` | 0       | 1 = carry `axis_tkeep` to `fifo_wkeep` |
| `USE_TID`   | 0       | 1 = carry `axis_tid` to `fifo_wid` |
| `IDW`       | 1       | `TID` width in bits |

---

## Port Map

| Port          | Direction | Width         | Description |
|---------------|-----------|---------------|-------------|
| `axis_clk`    | input     | 1             | Clock |
| `axis_rst_n`  | input     | 1             | Active-low asynchronous reset |
| `axis_tready` | output    | 1             | AXI-Stream ready (low only while a word is held and the FIFO is full) |
| `axis_tvalid` | input     | 1             | AXI-Stream data valid |
| `axis_tdata`  | input     | `[AXD-1:0]`   | AXI-Stream data |
| `axis_tlast`  | input     | 1             | AXI-Stream last beat of a packet (used when `USE_TLAST = 1`) |
| `axis_tkeep`  | input     | `[AXD/8-1:0]` | AXI-Stream byte qualifiers (used when `USE_TKEEP = 1`) |
| `axis_tid`    | input     | `[IDW-1:0]`   | AXI-Stream stream identifier (used when `USE_TID = 1`) |
| `fifo_wdata`  | output    | `[AXD-1:0]`   | FIFO write data |
| `fifo_wlast`  | output    | 1             | FIFO sideband: `TLAST` of this word (0 when `USE_TLAST = 0`) |
| `fifo_wkeep`  | output    | `[AXD/8-1:0]` | FIFO sideband: `TKEEP` of this word (all ones when `USE_TKEEP = 0`) |
| `fifo_wid`    | output    | `[IDW-1:0]`   | FIFO sideband: `TID` of this word (0 when `USE_TID = 0`) |
| `fifo_wena`   | output    | 1             | FIFO write enable |
| `fifo_full`   | input     | 1             | FIFO full flag (causes back-pressure) |

The sideband outputs are valid together with `fifo_wdata` whenever `fifo_wena` is high. A disabled sideband ignores its input and its output is constant, so the unused inputs may be tied off and the unused outputs left open.

---

## Architecture

A single holding register (`r_valid` plus the data and sideband registers) sits between the stream and the FIFO write port.

```mermaid
flowchart LR
    Src["AXI-Stream\nSource"] -- "tvalid / tdata\ntlast / tkeep / tid" --> HOLD["Holding\nregister"]
    HOLD -- "axis_tready" --> Src
    HOLD -- "wdata / wlast\nwkeep / wid" --> FIFO["Downstream\nFIFO"]
    HOLD -- "fifo_wena =\nr_valid & ~fifo_full" --> FIFO
    FIFO -- "fifo_full" --> HOLD
```

### Handshake

```
fifo_wena   = r_valid & ~fifo_full      // write the held word when the FIFO has room
axis_tready = ~r_valid | ~fifo_full     // accept a beat when the register is empty or leaving
```

- A beat accepted on `tvalid & tready` is captured in the register on the next clock and written to the FIFO in the following cycle (one clock of latency).
- While the FIFO has room the unit passes one beat per clock with no stall.
- When `fifo_full` rises while a word is held, the word stays in the register, `axis_tready` drops, and the word is written as soon as `fifo_full` clears. No beat is lost, repeated, or reordered.
- `fifo_full` may be a registered flag that lags the write that filled the FIFO by a clock; the unit only writes while `fifo_full` is low at the clock edge, so a lagging flag costs one word of slack in the FIFO model, not data.

---

## Verification

| File | Status | Description |
|------|--------|-------------|
| `hvl/axis_to_fifo_tb.sv` | **Complete** | Self-checking testbench, 4 configurations, in-order scoreboard |

The testbench instantiates `a2f_env` four times (defaults; `TLAST`+`TKEEP`+`TID` with `IDW = 4`; `TLAST` only; `TKEEP`+`TID` with `IDW = 8`). Each environment has a random stream source, a FIFO model with a registered full flag, and a scoreboard that matches every beat accepted by the stream side against what reaches the FIFO write port (data and every sideband, in order, exactly once). Disabled sidebands are checked for their constant value in every comparison.

### Test Cases (per configuration)

| Test | Description |
|------|-------------|
| **T1** | Single beat |
| **T2** | Burst of 8 beats in order |
| **T3** | FIFO full: `axis_tready` drops once the holding register is occupied, nothing is lost, and the stalled words arrive in order when the FIFO drains |
| **T4** | Beat after the FIFO drains: normal flow resumes |
| **T5** | Random streams (2000 beats x 4 valid/drain mixes) against the registered-full FIFO model |
| **T6** | Full-rate stream into a never-full FIFO: no `axis_tready` stall |
| **T7** | Reset with a word held: the word is discarded and the next stream is exact |

Result: 252 PASS, 0 FAIL. The bench was also run against the original design (an `axis_buffer` front end), which loses or corrupts words when `fifo_full` rises with a word in flight (T5, T6, T7 fail), and against 12 single-line RTL mutants of the holding register logic, all of which are caught.

---

## Known Issues / TODO

- `TKEEP` and `TID` are carried through unchanged; no byte compaction or stream demultiplexing is performed.

---

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-10-09 | `64784105` | Kyle D. Gilsdorf | Add optional `TLAST`, `TKEEP`, `TID` sidebands (FEAT-009). Replace the `axis_buffer` front end with a one-entry holding register: the old design dropped a word when `fifo_full` rose with a word in flight. Rewrite the testbench with four configurations and an in-order scoreboard. |
