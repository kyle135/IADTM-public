# Avalon Memory-Mapped

**Unit path:** `iadtm_ip/units/avalon/avalon_memory_mapped`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Parameterizable Avalon Memory-Mapped (Avalon-MM) slave backed by a small register file.
Writes honor per-byte enables, reads return after a fixed one- or two-cycle latency, and
`waitrequest` remains deasserted because the slave is always ready.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/avalon_memory_mapped.sv` | `avalon_memory_mapped` | **Implemented** |

---

## Interface

| Signal | Direction | Description |
|--------|-----------|-------------|
| `clk` | input | Clock |
| `reset` | input | Reset |
| `address[AW-1:0]` | master→slave | Register address |
| `read` | master→slave | Read request |
| `write` | master→slave | Write request |
| `writedata[D-1:0]` | master→slave | Write data |
| `readdata[D-1:0]` | slave→master | Read data |
| `readdatavalid` | slave→master | Read data valid |
| `waitrequest` | slave→master | Back-pressure; tied low |
| `byteenable[DW/8-1:0]` | master→slave | Per-byte write enables |

---

## Verification

`hvl/avalon_memory_mapped_tb.sv` is a directed, self-checking regression covering reset,
read/write behavior, byte enables, back-to-back writes, and the always-ready contract.

---

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
