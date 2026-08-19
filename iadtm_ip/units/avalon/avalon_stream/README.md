# Avalon Stream

**Unit path:** `iadtm_ip/units/avalon/avalon_stream`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Parameterizable Avalon Streaming (Avalon-ST) source/sink adapter. The source side drains
a FIFO-style interface; the sink side writes accepted stream data into a FIFO-style
interface and propagates backpressure through `ready`.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/avalon_stream.sv` | `avalon_stream` | **Implemented** |

---

## Interface

| Signal | Direction | Description |
|--------|-----------|-------------|
| `clk` | input | Clock |
| `reset` | input | Reset |
| `data[D-1:0]` | source→sink | Payload data |
| `valid` | source→sink | Data valid |
| `ready` | sink→source | Back-pressure |
| `startofpacket` | source→sink | Start of packet marker |
| `endofpacket` | source→sink | End of packet marker |
| `channel[C-1:0]` | source→sink | Optional channel select |
| `error[E-1:0]` | source→sink | Error indicators |

---

## Verification

`hvl/avalon_stream_tb.sv` is a directed, self-checking regression for source transfers,
sink transfers, FIFO empty/full handling, and backpressure.

---

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
