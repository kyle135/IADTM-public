# Avalon Stream

**Unit path:** `iadtm_ip/units/avalon/units/avalon_stream`

## Overview

Avalon Streaming (Avalon-ST) interface unit. The directory structure exists but no HDL
source files were found — this is a placeholder for a future Avalon-ST source, sink, or
pipe implementation.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/` | — | **No HDL files found** |

---

## Intended Design

An Avalon Streaming interface component. Expected interface signals:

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

No testbench exists.

---

## Known Issues / TODO

- [ ] Create HDL source file(s) for the Avalon-ST module (source, sink, or both).
- [ ] Write testbench after HDL is implemented.
