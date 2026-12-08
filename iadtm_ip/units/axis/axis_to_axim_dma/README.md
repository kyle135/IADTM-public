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

With `USE_TKEEP = 1`, `TKEEP` travels with each beat and drives `WSTRB`, so a partial beat
writes only its kept bytes. Each burst reports its AXI response (`BRESP`, and the first
error `RRESP` on the read-back path).

With `USE_READ = 1` the DMA is bidirectional: a second path reads INCR bursts from memory
through the AXI4 read channels (AR/R), buffers them in a second asynchronous FIFO, and
sends them on an AXI-Stream master (`m_axis_*`, own clock domain). The write and read paths
are independent and may run at the same time.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_to_axim_dma.sv` | `axis_to_axim_dma` | **Complete** (top level) |
| `hdl/axis_dma_write_engine.sv` | `axis_dma_write_engine` | **Complete** (AXI4 write-burst engine) |
| `hdl/axis_dma_read_engine.sv` | `axis_dma_read_engine` | **Complete** (AXI4 read-burst engine, `USE_READ`) |
| `hdl/axis_dma_stream_out.sv` | `axis_dma_stream_out` | **Complete** (AXI-Stream master for a registered-read FIFO, `USE_READ`) |

Instantiated units: `axis_to_fifo` (stream front end), `fifo_asynchronous` (clock-domain
crossing and buffering; a second instance carries the read-back path when `USE_READ = 1`).

---

## Module: `axis_to_axim_dma`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXI` | 1 | AXI ID width (not used; master with a single ID) |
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
| `USE_TLAST` | 0 | 1 = `TLAST`-aware completion and early termination; on the read-back path, `TLAST` output |
| `USE_TKEEP` | 0 | 1 = `s_axis_tkeep` travels through the FIFO and drives `WSTRB` on data beats |
| `USE_READ` | 0 | 1 = add the memory-to-stream (read-back) path |
| `RDSAMPLE` | `2**(AXL+1)` | Read-back FIFO depth in stream words (a power of two; two maximum-length bursts by default) |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `s_axis_clk`, `s_axis_rst_n` | input | Stream clock and active-low reset |
| `s_axis_tdata`, `s_axis_tvalid` | input | Stream data and valid |
| `s_axis_tlast` | input | Last beat of a packet (used when `USE_TLAST = 1`; ignored otherwise) |
| `s_axis_tkeep[AXB-1:0]` | input | Byte qualifiers (used when `USE_TKEEP = 1`; ignored otherwise, may be tied to all ones) |
| `s_axis_tready` | output | Stream ready (low only while the FIFO is full) |
| `m_axim_clk`, `m_axim_rst_n` | input | AXI clock and active-low reset |
| `m_axim_write_addr[31:0]` | input | Burst base address (byte address, aligned to the data width) |
| `m_axim_write_start` | input | Start a burst; sampled while idle, ignored while busy |
| `m_axim_write_length[AXL-1:0]` | input | Burst length in beats minus one (`AWLEN`) |
| `m_axim_write_busy` | output | High from an accepted start until the write response |
| `m_axim_write_done` | output | Idle level (complement of busy); its rising edge marks completion |
| `m_axim_write_beats[AXL:0]` | output | Data beats moved by the last burst (excludes padding beats) |
| `m_axim_write_tlast` | output | The last burst ended on a `TLAST` beat |
| `m_axim_write_resp[AXR-1:0]` | output | `BRESP` of the last burst (bit 1 set = `SLVERR` or `DECERR`) |
| `m_axim_aw*`, `m_axim_w*`, `m_axim_b*` | mixed | AXI4 write channels (INCR, full-width size; data strobes all ones, or `TKEEP` with `USE_TKEEP = 1`) |
| `m_axis_clk`, `m_axis_rst_n` | input | Read-back stream clock and active-low reset (`USE_READ = 1`) |
| `m_axis_tdata`, `m_axis_tvalid` | output | Read-back stream data and valid |
| `m_axis_tlast` | output | Last beat of a packet (`USE_TLAST = 1`; low otherwise) |
| `m_axis_tkeep[AXB-1:0]` | output | Byte qualifiers: all ones (reads move whole words) |
| `m_axis_tready` | input | Read-back stream ready |
| `m_axim_read_addr[31:0]` | input | Read burst base address (byte address, aligned to the data width) |
| `m_axim_read_start` | input | Start a read burst; sampled while the read path is idle, ignored while busy |
| `m_axim_read_length[AXL-1:0]` | input | Read burst length in beats minus one (`ARLEN`) |
| `m_axim_read_tlast` | input | Sampled with the start: end the packet with this burst (`USE_TLAST = 1`) |
| `m_axim_read_busy` | output | High from an accepted read start until the last beat is in the read FIFO |
| `m_axim_read_done` | output | Read idle level (complement of read busy); its rising edge marks completion |
| `m_axim_read_resp[AXR-1:0]` | output | `RRESP` of the first beat of the last read that carried an error, else `OKAY` |
| `m_axim_ar*`, `m_axim_r*` | mixed | AXI4 read channels (INCR, full-width size) |

`m_axim_write_beats`, `m_axim_write_tlast` and `m_axim_write_resp` are valid while
`m_axim_write_done` is high and clear when the next burst starts. `m_axim_read_resp` is
valid while `m_axim_read_done` is high and clears when the next read starts.

With `USE_READ = 0` the read outputs are held idle (`m_axim_read_done` high,
`m_axim_read_resp` `OKAY`; `ARVALID`, `RREADY` and `m_axis_tvalid` low) and the read inputs are ignored, so they may be tied off.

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

### `TKEEP` handling (`USE_TKEEP = 1`)

`TKEEP` travels through the FIFO with its beat (the FIFO word is `{tkeep, tlast, tdata}`,
as enabled) and becomes `WSTRB` on that beat, so only the kept bytes are written. A partial
last beat leaves the rest of its memory word unchanged, and a sparse `TKEEP` writes only the
bytes it marks. Padding beats after an early `TLAST` keep `WSTRB = 0`. `write_beats` counts
stream beats, not bytes; software that needs the byte length of a packet takes the `TKEEP`
of its last beat from the stream source, or reads the data back. A beat with `TKEEP = 0`
is moved as a data beat that writes nothing.

With `USE_TKEEP = 0`, `s_axis_tkeep` is ignored, the FIFO does not carry it, and every
data beat is written in full, as before. The read-back stream always has `TKEEP` all ones:
a read burst returns whole memory words.

### AXI responses

`m_axim_write_resp` is the `BRESP` of the last write burst. `m_axim_read_resp` is the
`RRESP` of the first beat of the last read burst that carried an error (`SLVERR` or
`DECERR`), or `OKAY` if none did; `EXOKAY` counts as `OKAY`. In both encodings bit 1 set
means an error.

A burst completes on any response: the DMA reports errors and does not retry or stop.
On a write error the slave may or may not have written the data. On a read error every
beat, the failing ones included, still goes to the read FIFO and the stream, so the stream
keeps the burst's length; software checks `m_axim_read_resp` before trusting the data.

### Read-back operation (`USE_READ = 1`)

1. Software sets `m_axim_read_addr`, `m_axim_read_length` and `m_axim_read_tlast` and
   pulses `m_axim_read_start`.
2. The read engine raises `ARVALID` at once and holds it until `ARREADY`. Each R beat goes
   into the read FIFO. `RREADY` is high while the FIFO has room, so a slow stream consumer
   stalls the R channel instead of losing a beat. The engine counts beats and ends the
   burst on beat `ARLEN`; it does not depend on `RLAST`.
3. `m_axim_read_done` rises when the last beat is in the read FIFO. The stream may still be
   sending the burst, so the next read can start while the previous one drains.
4. The stream side sends each word once it reaches its clock domain. `TDATA` and `TLAST`
   hold until `TREADY`, no output depends combinationally on `TREADY`, and with the
   consumer ready the stream runs at one beat per clock.

With `USE_TLAST = 1`, `m_axim_read_tlast = 1` puts `TLAST` on the final beat of the burst.
A packet that spans several bursts sets it on the last burst only. With `USE_TLAST = 0`,
`m_axis_tlast` stays low and the FIFO does not carry the flag.

- The paths share only the AXI clock and reset, and both may be busy at once. AXI does not
  order reads against writes, so to read back data the DMA wrote, start the read after
  `m_axim_write_done` rises (the write response has arrived).
- Neither path splits bursts. Software keeps each burst within a 4 KB page, as AXI
  requires.
- While the read FIFO is full, `RREADY` back-pressure holds the R channel and the slave.
  `RDSAMPLE` sets how much data can be in flight before that happens; the default holds two
  maximum-length bursts.
- As on the write path, assert both resets of the read FIFO together (`m_axim_rst_n` and
  `m_axis_rst_n`); a reset flushes any words not yet sent.

---

## Architecture

```mermaid
flowchart LR
    Src["AXI-Stream\nsource"] -- "tdata / tlast / tkeep / tvalid" --> A2F["axis_to_fifo\n(holding register)"]
    A2F -- "tready" --> Src
    A2F -- "wena / wdata / wlast / wkeep" --> FIFO["fifo_asynchronous\n(async CDC, {tkeep,tlast,tdata})"]
    FIFO -- "rdata / rlast / rkeep / empty" --> ENG["axis_dma_write_engine"]
    ENG -- "rena" --> FIFO
    CTL["start / addr / length"] --> ENG
    ENG -- "busy / done / beats / tlast / resp" --> CTL
    ENG -- "AW / W / B" --> MEM["AXI4 slave"]
    MEM -- "R" --> RENG["axis_dma_read_engine\n(USE_READ)"]
    RENG -- "AR" --> MEM
    RCTL["read start / addr / length / tlast"] --> RENG
    RENG -- "read busy / done / resp" --> RCTL
    RENG -- "wena / wdata / wlast" --> RFIFO["fifo_asynchronous\n(read-back CDC, {tlast,tdata})"]
    RFIFO -- "rdata / rlast / empty" --> SO["axis_dma_stream_out"]
    SO -- "rena" --> RFIFO
    SO -- "tdata / tlast / tvalid" --> Sink["AXI-Stream\nconsumer"]
    Sink -- "tready" --> SO
```

The write engine fetches from the FIFO with a registered read (data one clock after
`rena`), holds one word at a time, and keeps fetching while the previous beat is accepted
so a burst runs at one beat per clock when the slave is ready.

The stream output stage works the same way on the read-back FIFO: the word in the FIFO's
read register is the stream beat, `TVALID` marks it as not yet accepted, and the next word
is fetched in the cycle the current one is accepted. (`fifo_to_axis` is not used here
because it treats the FIFO's read data as valid while the FIFO is not empty, which a FIFO
with a registered read does not provide.)

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/axis_to_axim_dma_tb.sv` | **Complete** | Self-checking, 8 configurations, strict AXI4 write and read slaves and an AXI-Stream sink with protocol monitors. Last run 2026-11-30 (`aa8bfbfd`), after `BUG-067`: 12,655 / 12,755 / 12,765 PASS, 0 FAIL in Verilator 5.052 / Vivado 2024.2 xsim / Questa 2021.1 |

`dma_env` pairs a DUT configuration with a random stream source (100 MHz stream clock,
250 MHz AXI clock), a strict AXI4 write slave, a sentinel-filled memory model, and a
software model of what each burst must consume. The slave checks that `AWVALID` and
`WVALID` payloads are stable until accepted, `WLAST` is only on beat `AWLEN`, exactly
`AWLEN + 1` beats follow each address, strobes are all-ones or zero (with
`USE_TKEEP = 1`, any non-zero pattern on data beats; the memory model merges bytes by
`WSTRB`), and each burst gets one response. The slave can return any `BRESP` per burst and
any `RRESP` per beat; every burst checks `m_axim_write_resp` and every read checks
`m_axim_read_resp`. Without `USE_TKEEP` the source drives random `TKEEP`, which the DMA
must ignore. Every test ends with a memory image compare. The bench scrambles the
address, length and `TLAST` request inputs after each start pulse, so the DMA must latch
them.

For the read-back path, a strict AXI4 read slave serves the same memory with random
`RVALID` gaps and checks that the `AR` payload is stable until accepted, that the burst is
INCR, full-width and aligned, and that it stays within a 4 KB page. An AXI-Stream sink on a
third clock (about 143 MHz) drives random `TREADY`, checks that `TVALID`, `TDATA` and
`TLAST` hold until accepted, and compares every beat (data, `TLAST`, and `TKEEP` all ones) with the model.

| Environment | `USE_TLAST` | `USE_TKEEP` | FIFO | `AWREADY` / `ARREADY` | `WREADY` / `RVALID` / `TREADY` | `USE_READ` | Read FIFO |
|-------------|-------------|-------------|------|-----------------------|--------------------------------|------------|-----------|
| env0 | 0 | 0 | 64 | only after `VALID` (strict) | 100% | 0 | - |
| env1 | 1 | 0 | 64 | only after `VALID` (strict) | 100% | 1 | 512 |
| env2 | 1 | 0 | 16 | random | 50% | 1 | 16 |
| env3 | 0 | 0 | 16 | always | 70% | 1 | 16 |
| env4 | 1 | 0 | 2048 | always | 100% | 1 | 2048 |
| env5 | 0 | 0 | 2048 | only after `VALID` (strict) | 100% | 0 | - |
| env6 | 1 | 1 | 16 | random | 60% | 1 | 16 |
| env7 | 0 | 1 | 64 | only after `VALID` (strict) | 100% | 0 | - |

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
| **TK** | (`USE_TKEEP`) 24 packets with a partial last beat and some sparse `TKEEP` beats, random burst lengths: only the kept bytes change (sentinel bytes around them survive) |
| **TE** | `BRESP` `SLVERR`, `DECERR`, `EXOKAY`, `SLVERR`, `OKAY` on five bursts: each completes and reports its response |

| Test | Description |
|------|-------------|
| **R0** | (`USE_READ = 0`) A read start is ignored; `AR`/`R` and the stream master stay quiet |
| **R1** | Round trip: write a stream with the DMA, read it back as one 32-beat burst (the stream returns the source's words) and as four bursts forming one packet (`TLAST` only on the last beat) |
| **R2** | Single-beat reads (`ARLEN = 0`) at random addresses |
| **R3** | One 256-beat read; at full rate, one beat per clock on `R` and on the stream |
| **R4** | 40 reads with random lengths, addresses and `TLAST` requests, random `RVALID` gaps and `TREADY` |
| **R5** | Read start while busy is ignored |
| **R6** | Slow sink (10% `TREADY`), slow slave (10% `RVALID`), and a mix; `TVALID` does not wait for `TREADY` |
| **R7** | Write and read bursts at the same time, to separate regions |
| **R8** | (small FIFO) Read FIFO full: `RREADY` back-pressure, the FIFO takes its depth, nothing lost |
| **R9** | (deep FIFO) 1500 words buffered in the read FIFO, then drained |
| **R10** | Reset mid-read: idle, `AR`/`R` and stream quiet, read FIFO flushed, next read exact |
| **RE** | `RRESP` errors on chosen beats (first, middle, last, two in one burst), `EXOKAY`, then a clean read: `m_axim_read_resp` holds the first error, the data still reaches the stream, and a clean read reports `OKAY` |

22 single-line RTL mutants of the engine were run against the bench; every mutant that
changes behavior at the top level is caught (one mutant, removing the `USE_TLAST` gate on
the engine's `fifo_rlast`, is equivalent here because the top level ties `fifo_rlast` low
when `USE_TLAST = 0`).

25 single-point mutants of the read-back path (15 in `axis_dma_read_engine`, 6 in
`axis_dma_stream_out`, 4 in the top-level read wiring and tie-offs), plus two write-engine
mutants that pass `write_addr` and `write_length` through instead of latching them, were
run against the bench. All are caught except two that do not change behavior: writing the
FIFO on `RVALID` without `RREADY` (the FIFO already ignores writes while full) and removing
the `TVALID` gate on `TLAST` (`TLAST` is not meaningful while `TVALID` is low).

---

## Known Issues / TODO

- One burst in flight per direction: the next start waits for the previous burst's write
  response, or for the last beat of the previous read.
- Errors are reported, not acted on: a burst completes on any response, and the DMA does
  not retry or stop after an error.
- With `USE_TKEEP = 1`, the status reports beats, not bytes.

---

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-12-07 | `d3e1e797` | Kyle D. Gilsdorf | Documentation: the verification row gives the 2026-11-30 run of all 8 configurations (12,655 / 12,755 / 12,765 PASS in Verilator / xsim / Questa) instead of the pre-`BUG-067` 7,357 with a re-run pending; revision hashes filled in. |
| 2026-11-30 | `6859fbce` | Kyle D. Gilsdorf | Honor `TKEEP` and report AXI responses (BUG-067): `USE_TKEEP` and `s_axis_tkeep` (carried through the FIFO, drives `WSTRB` on data beats), `m_axis_tkeep` (all ones), `m_axim_write_resp` (`BRESP` of the burst) and `m_axim_read_resp` (first error `RRESP` of the read). The read FIFO no longer takes the write FIFO's word width. Bench: byte-merging memory model, per-burst `BRESP` and per-beat `RRESP`, random `TKEEP` without `USE_TKEEP`, tests TK, TE, RE, env6 and env7. Not yet run in a simulator. |
| 2026-10-30 | `50696755` | Kyle D. Gilsdorf | Add the optional memory-to-stream (read-back) path (FEAT-025): `USE_READ`, `RDSAMPLE`, an AXI-Stream master (`m_axis_*`, own clock), read control (`m_axim_read_*`) and the AXI4 read channels. New `axis_dma_read_engine` (AR/R into a second `fifo_asynchronous`, `RREADY` back-pressure while it is full) and `axis_dma_stream_out` (stream master for a FIFO with a registered read; `fifo_to_axis` assumes look-ahead data). With `USE_TLAST = 1`, `m_axim_read_tlast` ends a packet on a burst's final beat. `USE_READ = 0` holds the read outputs idle. Bench: AXI4 read slave and AXI-Stream sink with protocol monitors, tests R0-R10, control inputs scrambled after each start; 25 read-path mutants run. |
| 2026-10-09 | `64784105` | Kyle D. Gilsdorf | Add optional `TLAST`-aware completion and early termination (FEAT-010): `USE_TLAST`, `s_axis_tlast`, `m_axim_write_beats`, `m_axim_write_tlast`. Replace the `fifo_to_axim` back end with `axis_dma_write_engine` (the previous path required `AWREADY` before raising `AWVALID`, which deadlocks against an AXI slave that waits for `AWVALID`, and assumed a look-ahead FIFO). Pick up the `axis_to_fifo` data-loss fix. Pass the FIFO address width to its memory (`fifo_asynchronous` aliased addresses above 1024 words). Enable `iverilog_all` and rewrite the testbench with a strict AXI slave, memory model, protocol monitors and watchdog. |
