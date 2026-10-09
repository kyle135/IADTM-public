# axis_to_axim_dma

**Unit path:** `iadtm_ip/units/axis/axis_to_axim_dma`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

An AXI-Stream to AXI4 Memory-Mapped DMA bridge. Accepts streaming data on an AXI-Stream
slave interface (own clock domain), buffers it in an asynchronous FIFO, and writes it in
INCR bursts to memory via an AXI4 write master (AW/W/B).

With `USE_TLAST = 1` the DMA is packet-aware: a burst ends when `TLAST` arrives. `TLAST`
on the final beat completes the burst normally; `TLAST` earlier terminates it early, and
the burst status reports how many data beats were moved.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_to_axim_dma.sv` | `axis_to_axim_dma` | **Complete** (top level) |
| `hdl/axis_dma_write_engine.sv` | `axis_dma_write_engine` | **Complete** (AXI4 write-burst engine) |

Instantiated units: `axis_to_fifo` (stream front end), `fifo_asynchronous` (clock-domain
crossing and buffering).

---

## Module: `axis_to_axim_dma`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXI` | 1 | AXI ID width (not used; write-only master with a single ID) |
| `AXA` | 32 | AXI address width |
| `AXL` | 8 | Burst length width (a burst has up to `2**AXL` beats) |
| `AXS` | 3 | Burst size width |
| `AXT` | 2 | Burst type width |
| `AXP` | 3 | Protection flags width (not used) |
| `AXC` | 3 | Cache flags width (not used) |
| `AXD` | 64 | Data width |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |
| `AXSAMPLE` | 8192 | FIFO depth in stream words |
| `USE_TLAST` | 0 | 1 = `TLAST`-aware completion and early termination |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `s_axis_clk`, `s_axis_rst_n` | input | Stream clock and active-low reset |
| `s_axis_tdata`, `s_axis_tvalid` | input | Stream data and valid |
| `s_axis_tlast` | input | Last beat of a packet (used when `USE_TLAST = 1`; ignored otherwise) |
| `s_axis_tready` | output | Stream ready (low only while the FIFO is full) |
| `m_axim_clk`, `m_axim_rst_n` | input | AXI clock and active-low reset |
| `m_axim_write_addr[31:0]` | input | Burst base address (byte address, aligned to the data width) |
| `m_axim_write_start` | input | Start a burst; sampled while idle, ignored while busy |
| `m_axim_write_length[AXL-1:0]` | input | Burst length in beats minus one (`AWLEN`) |
| `m_axim_write_busy` | output | High from an accepted start until the write response |
| `m_axim_write_done` | output | Idle level (complement of busy); its rising edge marks completion |
| `m_axim_write_beats[AXL:0]` | output | Data beats moved by the last burst (excludes padding beats) |
| `m_axim_write_tlast` | output | The last burst ended on a `TLAST` beat |
| `m_axim_aw*`, `m_axim_w*`, `m_axim_b*` | mixed | AXI4 write channels (INCR, full-width size, all-ones strobes for data) |

`m_axim_write_beats` and `m_axim_write_tlast` are valid while `m_axim_write_done` is high
and clear when the next burst starts.

### Operation

1. Software (or a controller) sets `m_axim_write_addr` and `m_axim_write_length` and
   pulses `m_axim_write_start`.
2. The engine raises `AWVALID` immediately (it does not wait for `AWREADY` before
   asserting `AWVALID`, as AXI requires) and offers write data as the FIFO delivers it;
   data may be offered before the address is accepted.
3. The burst finishes on the write response (`BVALID`); `m_axim_write_done` rises.

If the FIFO runs dry mid-burst the engine holds `WVALID` low until the next word arrives;
`AWVALID` stays asserted until accepted. The stream side applies back-pressure through
`s_axis_tready` when the FIFO fills; no word is lost.

### `TLAST` handling (`USE_TLAST = 1`)

`TLAST` travels through the FIFO with its beat. An AXI burst length cannot shrink once
`AWLEN` has been issued, so early termination is done on the write data channel:

| Case | Behavior | `write_beats` | `write_tlast` |
|------|----------|---------------|---------------|
| `TLAST` on the final beat (packet = burst) | Normal completion | `length + 1` | 1 |
| `TLAST` before the final beat (packet shorter than the burst) | The remaining beats are sent with `WSTRB = 0`, `WLAST` on the final beat; memory is not modified by them | beats up to and including the `TLAST` beat | 1 |
| No `TLAST` within the burst (packet longer than the burst) | Burst completes at `length + 1` beats | `length + 1` | 0 |

The next burst starts with the word after the `TLAST` word, so packets are never merged
and a packet longer than one burst continues in the next burst. Software computes the
packet length as the sum of `write_beats` over the bursts up to the one that reports
`write_tlast = 1`. With `USE_TLAST = 0`, `s_axis_tlast` is ignored and every burst moves
`length + 1` words.

---

## Architecture

```mermaid
flowchart LR
    Src["AXI-Stream\nsource"] -- "tdata / tlast / tvalid" --> A2F["axis_to_fifo\n(holding register)"]
    A2F -- "tready" --> Src
    A2F -- "wena / wdata / wlast" --> FIFO["fifo_asynchronous\n(async CDC, {tlast,tdata})"]
    FIFO -- "rdata / rlast / empty" --> ENG["axis_dma_write_engine"]
    ENG -- "rena" --> FIFO
    CTL["start / addr / length"] --> ENG
    ENG -- "busy / done / beats / tlast" --> CTL
    ENG -- "AW / W / B" --> MEM["AXI4 slave"]
```

The engine fetches from the FIFO with a registered read (data one clock after `rena`),
holds one word at a time, and keeps fetching while the previous beat is accepted so a
burst runs at one beat per clock when the slave is ready.

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/axis_to_axim_dma_tb.sv` | **Complete** | Self-checking, 6 configurations, strict AXI4 write slave with protocol monitors; 4949 PASS, 0 FAIL |

`dma_env` pairs a DUT configuration with a random stream source (100 MHz stream clock,
250 MHz AXI clock), a strict AXI4 write slave, a sentinel-filled memory model, and a
software model of what each burst must consume. The slave checks that `AWVALID` and
`WVALID` payloads are stable until accepted, `WLAST` is only on beat `AWLEN`, exactly
`AWLEN + 1` beats follow each address, strobes are all-ones or zero, and each burst gets
one response. Every test ends with a memory image compare.

| Environment | `USE_TLAST` | FIFO | `AWREADY` | `WREADY` |
|-------------|-------------|------|-----------|----------|
| env0 | 0 | 64 | only after `AWVALID` (strict) | 100% |
| env1 | 1 | 64 | only after `AWVALID` (strict) | 100% |
| env2 | 1 | 16 | random | 50% |
| env3 | 0 | 16 | always | 70% |
| env4 | 1 | 2048 | always | 100% |
| env5 | 0 | 2048 | only after `AWVALID` (strict) | 100% |

| Test | Description |
|------|-------------|
| **T1** | 4 bursts of 8 beats, packets aligned with bursts |
| **T2** | Single-beat bursts (`AWLEN = 0`) |
| **T3** | One 64-beat burst |
| **T4** | Random burst lengths, random stream gaps and slave back-pressure |
| **T5** | (`USE_TLAST`) packets shorter than, equal to and longer than the burst: padding beats, status, continuation |
| **T6** | Start while busy is ignored |
| **T7** | Slow slave (10% `WREADY`), slow stream (10% valid), and a mix |
| **T8** | (small FIFO) FIFO full, stream back-pressure, nothing lost |
| **T9** | (deep FIFO) 1500 words buffered, drained in 256-beat bursts |
| **T10** | Reset mid-burst (no data and partial burst): idle, AXI quiet, FIFO flushed, next burst exact |

22 single-line RTL mutants of the engine were run against the bench; every mutant that
changes behavior at the top level is caught (one mutant, removing the `USE_TLAST` gate on
the engine's `fifo_rlast`, is equivalent here because the top level ties `fifo_rlast` low
when `USE_TLAST = 0`).

---

## Known Issues / TODO

- The AXI response (`BRESP`) is not interpreted; the burst completes on any response and
  errors are not reported.
- Write-only. Add an optional memory-to-stream/read-back mode if bidirectional DMA is
  required.
- `TKEEP` is not used: partial last beats are written as full words.

---

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-10-09 | `64784105` | Kyle D. Gilsdorf | Add optional `TLAST`-aware completion and early termination (FEAT-010): `USE_TLAST`, `s_axis_tlast`, `m_axim_write_beats`, `m_axim_write_tlast`. Replace the `fifo_to_axim` back end with `axis_dma_write_engine` (the previous path required `AWREADY` before raising `AWVALID`, which deadlocks against an AXI slave that waits for `AWVALID`, and assumed a look-ahead FIFO). Pick up the `axis_to_fifo` data-loss fix. Pass the FIFO address width to its memory (`fifo_asynchronous` aliased addresses above 1024 words). Enable `iverilog_all` and rewrite the testbench with a strict AXI slave, memory model, protocol monitors and watchdog. |
