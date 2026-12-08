# axim_fifo

**Unit path:** `iadtm_ip/units/axim/axim_fifo`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4 read master that moves one INCR burst into a FIFO write port. A start pulse while
idle latches the address and length and raises `ARVALID`, which holds until `ARREADY`.
Each accepted R beat is written to the FIFO in the same clock; `RREADY` is high only while
the FIFO has room, so a full FIFO stalls the R channel instead of losing a beat. The burst
ends on beat `ARLEN` (counted, not taken from `RLAST`), `ARSIZE` is the full data width,
and the first error `RRESP` of a burst is held on `m_axim_read_resp`.

Until 2026-12-07 (`BUG-075`) the unit raised `ARVALID` only while `ARREADY` was already
high and dropped it a clock later whether or not it had been accepted (a slave that waits
for `ARVALID` deadlocked it), kept `RREADY` high while the FIFO was full (beats were
written into a full FIFO), could hang if the `RLAST` beat arrived while the FIFO was full,
drove `ARSIZE` as 8 bytes for any data width, and spent 8 clocks in a reset state after
every burst.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_fifo.sv` | `axim_fifo` | **Implemented** |

---

## Module: `axim_fifo`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXI` | 1 | AXI ID width |
| `AXA` | 32 | Address bus width |
| `AXL` | 8 | Burst length width |
| `AXS` | 3 | Burst size width |
| `AXT` | 2 | Burst type width |
| `AXP` | 3 | Protection flags width |
| `AXC` | 3 | Cache flags width |
| `AXD` | 64 | Data bus width |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |

### Interface

| Port | Dir | Description |
|---|---|---|
| `m_axim_read_addr[AXA-1:0]` | in | Burst base address (aligned to the data width) |
| `m_axim_read_length[AXL-1:0]` | in | Beats minus one (`ARLEN`) |
| `m_axim_read_start` | in | Start pulse, sampled while idle |
| `m_axim_read_busy` | out | High from an accepted start until the last beat |
| `m_axim_read_done` | out | Idle level (complement of busy) |
| `m_axim_read_resp[AXR-1:0]` | out | First `SLVERR`/`DECERR` of the last burst, else `OKAY`; clears on the next start |
| `m_axim_ar*`, `m_axim_r*` | | AXI4 read channels (`ARSIZE` full width, `ARBURST` INCR) |
| `fifo_wena`, `fifo_wdata[AXD-1:0]` | out | FIFO write, one per accepted R beat (combinational) |
| `fifo_full` | in | FIFO full; gates `RREADY` |

`AXI`, `AXP` and `AXC` are accepted for interface compatibility and not used.

---

## Verification

`hvl/axim_fifo_tb.sv` (`make verilator_all`) pairs the DUT with an inline AXI read slave
and an 8-deep behavioral FIFO:

| Test | Checks |
|---|---|
| T1 | FIFO empty after reset |
| T2 | 16-beat burst, drained as it arrives |
| T3 | Strict slave: `ARREADY` only after `ARVALID` has been high for two clocks |
| T4 | 32 beats into the 8-deep FIFO, not drained for 40 clocks, then slowly |
| T5 | `SLVERR` on one beat is held on `m_axim_read_resp`; a clean burst clears it |

Monitors in every test: `ARVALID` holds until accepted, and the FIFO is never written
while full. The address and length inputs are scrambled after each start, so the unit
must latch them. T3 to T5 and the monitors were added with the fix; the bench passes 85 of 85
(Verilator 5.052, 2026-12-07).

---

## Known Issues / TODO

No unit-specific open item is recorded. The module is intentionally a read-to-FIFO data
mover; it does not implement AXI write channels.
